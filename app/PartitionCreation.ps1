# Loaded by the partition manager. Only creates volumes on available space.
function Get-CreateState([int]$number) {
    $d=Get-Disk -Number $number -ErrorAction Stop
    if ($d.IsBoot -or $d.IsSystem -or $d.IsOffline -or $d.IsReadOnly -or [string]$d.HealthStatus -ne 'Healthy') { throw 'Only healthy, online, writable non-system disks are supported for creation in this preview.' }
    if ([string]$d.BusType -notin @('USB','SATA','ATA','NVMe','SAS','File Backed Virtual','Virtual','SCSI')) {throw 'Unsupported disk bus type.'}
    if ([string]::IsNullOrWhiteSpace([string]$d.UniqueId)) {throw 'Disk identity unavailable.'}
    if (@(Get-Disk | Where-Object { [string]$_.UniqueId -eq [string]$d.UniqueId }).Count -ne 1) {throw 'Disk identity ambiguous.'}
    $os=Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop
    if ($os.DiskNumber -eq $d.Number) {throw 'The Windows disk is protected from partition creation in this preview.'}
    $style=[string]$d.PartitionStyle
    if ($style -notin @('GPT','MBR','RAW')) {throw 'Unsupported partition style.'}
    $parts=@()
    if ($style -ne 'RAW') {
        $parts=@(Get-Partition -ErrorAction Stop | Where-Object {$_.DiskNumber -eq $number})
        foreach($p in $parts){if($p.IsBoot -or $p.IsSystem){throw 'Disk contains an active system partition.'}}
    }
    $layout=Disk-LayoutSignature $parts
    return @{Disk=$d; Layout=$layout; Style=$style; Max=[uint64]$d.LargestFreeExtent}
}
function Assert-CreateState($original) {
    $s=Get-CreateState $original.Disk.Number
    if ([string]$s.Disk.UniqueId -cne [string]$original.Disk.UniqueId -or [string]$s.Disk.SerialNumber -cne [string]$original.Disk.SerialNumber -or $s.Disk.Size -ne $original.Disk.Size -or $s.Style -ne $original.Style -or $s.Layout -cne $original.Layout -or $s.Max -ne $original.Max) {throw 'Disk identity or layout changed. Reopen the dialog.'}
    return $s
}
function Show-CreatePartition {
    Ensure-QueueEmpty
    $disks=@(Get-Disk | Sort-Object Number)
    $pick=New-Object Windows.Forms.Form; $pick.Text='NodeDistro | Create partition'; $pick.Size=New-Object Drawing.Size(660,270); $pick.StartPosition='CenterParent'; $pick.FormBorderStyle='FixedDialog'; $pick.MaximizeBox=$false; $pick.MinimizeBox=$false; $pick.Font=$form.Font
    $pick.Controls.Add((New-Text 'Choose the physical disk. Existing partitions will not be resized or deleted.' 16 15 610 45))
    $combo=New-Object Windows.Forms.ComboBox; $combo.DropDownStyle='DropDownList'; $combo.SetBounds(16,65,610,30)
    foreach($disk in $disks){[void]$combo.Items.Add(('Disk {0} | {1} | {2} | {3}' -f $disk.Number,$disk.FriendlyName,(GiB $disk.Size),$disk.PartitionStyle))}
    $pick.Controls.Add($combo)
    $pick.Controls.Add((New-Text 'Only unused, unallocated space is eligible. RAW disks require initialization first.' 16 108 610 45))
    $next=New-Button 'Continue' 400 165 105 36; $next.DialogResult='OK'; $cancel=New-Button 'Cancel' 515 165 105 36; $cancel.DialogResult='Cancel'; $pick.Controls.AddRange(@($next,$cancel)); $pick.CancelButton=$cancel
    try {if($pick.ShowDialog($form) -ne 'OK' -or $combo.SelectedIndex -lt 0){return}; $number=$disks[$combo.SelectedIndex].Number} finally {$pick.Dispose()}
    $s=Get-CreateState $number
    if($s.Style -eq 'RAW'){
        $token="INITIALIZE DISK $number"
        $answer=Input-Dialog 'Initialize RAW disk' ("Disk $number | $($s.Disk.FriendlyName) | $(GiB $s.Disk.Size). Initializing writes a GPT partition table. RAW can also mean damaged metadata; do not initialize a disk containing recoverable files. Type $token only if this is a known empty disk.") ''
        if($answer -cne $token){return}
        $s=Assert-CreateState $s
        Log "START Initialize disk $number GPT"
        Initialize-Disk -InputObject $s.Disk -PartitionStyle GPT -ErrorAction Stop | Out-Null
        Log "SUCCESS Initialize disk $number GPT"
        Refresh-Disks; Notice 'Disk initialized. Select Create partition again to create a volume.'; return
    }
    $max=[uint64][Math]::Floor([double]$s.Max/1MB)
    if($max -lt 32){throw 'No usable contiguous unallocated space (at least 32 MiB required). Free space inside an existing volume is not unallocated space.'}
    $answer=Input-Dialog 'New partition size' ("Disk $number | $($s.Disk.FriendlyName). Largest available extent: $(GiB $s.Max). Enter size in MiB (32-$max), or MAX. Windows will assign an available drive letter and format the new partition as NTFS.") 'MAX'
    if($null -eq $answer){return}
    [uint64]$n=0; $useMax=$answer.Trim() -ieq 'MAX'
    if(-not $useMax -and (-not [uint64]::TryParse($answer,[ref]$n) -or $n -lt 32 -or $n -gt $max)){throw 'Invalid size.'}
    $label=Input-Dialog 'Volume label' 'Enter the new volume name (letters, numbers, spaces, hyphen or underscore; maximum 32 characters).' 'NodeDistro Data'
    if($null -eq $label){return}; if($label -notmatch '^[A-Za-z0-9 _-]{1,32}$'){throw 'Invalid volume label.'}
    $desc=if($useMax){'maximum available space'}else{"$n MiB"}
    if(-not (Confirm "Create a new NTFS partition using $desc on Disk $number ($($s.Disk.FriendlyName))? Existing partitions will remain unchanged. Verify your backup first.")){return}
    $s=Assert-CreateState $s
    Log "START Create partition on disk $number ($desc)"
    $argsCreate=@{DiskNumber=$number;AssignDriveLetter=$true;ErrorAction='Stop'}
    if($useMax){$argsCreate.UseMaximumSize=$true}else{$argsCreate.Size=[uint64]($n*1MB)}
    $new=@(New-Partition @argsCreate)
    if($new.Count -ne 1){throw 'Unexpected creation result. Inspect the disk; no formatting was attempted.'}
    $live=Get-Disk -Number $number -ErrorAction Stop
    if([string]$live.UniqueId -cne [string]$s.Disk.UniqueId){throw 'Disk identity changed after creation. Formatting skipped.'}
    $p=Get-Partition -DiskNumber $number -PartitionNumber $new[0].PartitionNumber -ErrorAction Stop
    if($p.Offset -ne $new[0].Offset -or $p.Size -ne $new[0].Size -or [string]$p.Guid -cne [string]$new[0].Guid -or $p.IsSystem -or $p.IsBoot -or [string]$p.DriveLetter -notmatch '^[A-Z]$'){throw 'New partition identity could not be verified. Formatting skipped.'}
    $existing=@(Get-Partition -DiskNumber $number | Where-Object {$_.PartitionNumber -ne $p.PartitionNumber})
    if((Disk-LayoutSignature $existing) -cne $s.Layout){throw 'Existing layout changed. Formatting skipped; inspect Disk Management.'}
    $v=Get-VolumeFor $p
    if($null -eq $v -or [string]$v.FileSystem -notin @('','RAW','Unknown')){throw 'New volume is not reporting an unformatted file system. Formatting skipped.'}
    Format-Volume -InputObject $v -FileSystem NTFS -NewFileSystemLabel $label -Confirm:$false -ErrorAction Stop | Out-Null
    Log "SUCCESS Create $($p.DriveLetter): on disk $number"; Refresh-Disks; Notice "Created $($p.DriveLetter): as NTFS."
}
