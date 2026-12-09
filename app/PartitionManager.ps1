# NodeDistro Partition Manager 0.7 - Windows PowerShell 5.1 / Windows 10-11
#requires -Version 5.1
#requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
Import-Module Storage -ErrorAction Stop
$script:pending = $null
$script:logPath = Join-Path $env:LOCALAPPDATA 'NodeDistro\PartitionManager\operations.log'
New-Item -ItemType Directory -Path (Split-Path $script:logPath) -Force | Out-Null
function Log([string]$s) { try { Add-Content -LiteralPath $script:logPath -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date),$s) } catch {} }
function Notice([string]$s) { [void][Windows.Forms.MessageBox]::Show($form,$s,'NodeDistro Partition Manager','OK','Information') }
function Fail([string]$s) { Log "ERROR: $s"; [void][Windows.Forms.MessageBox]::Show($form,$s,'Operation blocked / failed','OK','Error') }
function Confirm([string]$s) { return ([Windows.Forms.MessageBox]::Show($form,$s,'Confirm operation','YesNo','Warning','Button2') -eq 'Yes') }
function GiB($n) { return ('{0:N2} GiB' -f ([double]$n / 1GB)) }
function Selected { if ($grid.SelectedRows.Count -ne 1) { throw 'Select one partition first.' }; $r=$grid.SelectedRows[0].Tag; if ($null -eq $r) { throw 'Select an existing partition, not unallocated space.' }; return $r }
function Get-VolumeFor($p) { $v = @($p | Get-Volume -ErrorAction SilentlyContinue); if ($v.Count -eq 1) { return $v[0] }; return $null }
function Snapshot($d,$p) { return [pscustomobject]@{ Disk=[int]$d.Number; DiskId=[string]$d.UniqueId; Partition=[int]$p.PartitionNumber; Offset=[uint64]$p.Offset; Size=[uint64]$p.Size; PartitionId=[string]$p.Guid; Letter=[string]$p.DriveLetter; Name=[string]$d.FriendlyName } }
function Recheck($r) {
    $d=Get-Disk -Number $r.Disk
    $p=Get-Partition -DiskNumber $r.Disk -PartitionNumber $r.Partition
    if (-not $r.DiskId -or [string]$d.UniqueId -ne $r.DiskId -or $p.Offset -ne $r.Offset -or $p.Size -ne $r.Size -or [string]$p.Guid -ne $r.PartitionId -or [string]$p.DriveLetter -ne $r.Letter) { throw 'Disk layout or identity changed. Refresh and choose the partition again.' }
    if (@(Get-Disk | Where-Object { [string]$_.UniqueId -eq $r.DiskId }).Count -ne 1) {throw 'Disk identity is ambiguous.'}
    return @{ Disk=$d; Partition=$p; Volume=(Get-VolumeFor $p) }
}
function Check-Allowed($state,[string]$op) {
    $d=$state.Disk; $p=$state.Partition; $v=$state.Volume
    if ($d.IsOffline -or $d.IsReadOnly -or $p.IsReadOnly -or $p.IsHidden -or $p.IsSystem -or $p.IsShadowCopy -or $p.NoDefaultDriveLetter) { throw 'Protected, hidden, offline or read-only partition.' }
    if ([string]$d.HealthStatus -ne 'Healthy' -or $null -eq $v -or [string]$v.HealthStatus -ne 'Healthy') { throw 'Disk or volume is not reporting Healthy. Back up your files and diagnose before changing its layout.' }
    if ([string]$p.DriveLetter -notmatch '^[A-Z]$') { throw 'Only mounted drive-letter partitions are supported.' }
    if ([string]$d.PartitionStyle -eq 'GPT') {
        if ([string]$p.GptType -notmatch '^\{?ebd0a0a2-b9e5-4433-87c0-68b6b72699c7\}?$') { throw 'Only GPT basic data partitions are supported.' }
    } elseif ([string]$d.PartitionStyle -eq 'MBR') {
        if ([int]$p.MbrType -ne 7) { throw 'Only MBR type 07 data partitions are supported.' }
    } else { throw 'Unsupported partition style.' }
    if ([string]$v.FileSystem -ne 'NTFS') { throw 'This version supports changes to NTFS volumes only.' }
    try {
        $enc = @(Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume | Where-Object { $_.DriveLetter -eq ($p.DriveLetter.ToString()+':') })
        if ($enc.Count -ne 1) { throw 'No unique encryption status.' }
        $conv = Invoke-CimMethod -InputObject $enc[0] -MethodName GetConversionStatus
        if ($conv.ReturnValue -ne 0 -or $conv.ConversionStatus -ne 0) { throw 'Volume is encrypted or encryption status is unknown.' }
    } catch { throw ('Cannot verify a fully decrypted volume. Changes are blocked. '+$_.Exception.Message) }
    if ($op -in @('Delete','Format')) {
        if ($p.IsBoot -or $p.IsSystem -or $d.IsBoot -or $d.IsSystem -or ($p.DriveLetter.ToString()+':') -eq $env:SystemDrive) { throw 'Deletion on a Windows boot/system disk is blocked in this version.' }
        $letter=$p.DriveLetter.ToString()+':'
        $pages=@(Get-CimInstance Win32_PageFileUsage -ErrorAction Stop)+@(Get-CimInstance Win32_PageFileSetting -ErrorAction Stop)
        if (@($pages | Where-Object { $_.Name -like "$letter\*" }).Count -gt 0) { throw 'Cannot delete a page-file volume.' }
    }
}
function Update-Pending { if ($null -eq $script:pending) { $pendingLabel.Text='No pending operation'; $apply.Enabled=$false; $undo.Enabled=$false } else { $pendingLabel.Text=$script:pending.Description; $apply.Enabled=$true; $undo.Enabled=$true } }
function New-Text([string]$s,[int]$x,[int]$y,[int]$w,[int]$h) { $l=New-Object Windows.Forms.Label; $l.Text=$s; $l.SetBounds($x,$y,$w,$h); return $l }
function New-Button([string]$s,[int]$x,[int]$y,[int]$w,[int]$h) { $b=New-Object Windows.Forms.Button; $b.Text=$s; $b.SetBounds($x,$y,$w,$h); return $b }
$form=New-Object Windows.Forms.Form
$form.Text='NodeDistro Partition Manager | 0.7 Preview'; $form.StartPosition='CenterScreen'; $form.Size=New-Object Drawing.Size(1180,790); $form.MinimumSize=New-Object Drawing.Size(1030,680); $form.Font=New-Object Drawing.Font('Segoe UI',10); $form.BackColor=[Drawing.Color]::WhiteSmoke
$header=New-Object Windows.Forms.Panel; $header.Dock='Top'; $header.Height=72; $header.BackColor=[Drawing.Color]::FromArgb(21,33,54)
$title=New-Text 'NodeDistro  /  Partition Manager' 18 10 900 32; $title.Font=New-Object Drawing.Font('Segoe UI',19,[Drawing.FontStyle]::Bold); $title.ForeColor=[Drawing.Color]::White; $header.Controls.Add($title)
$subtitle=New-Text 'Storage management  |  Windows-native engine  |  Preview' 20 45 900 22; $subtitle.ForeColor=[Drawing.Color]::Gainsboro; $header.Controls.Add($subtitle)
$actions=New-Object Windows.Forms.Panel; $actions.Dock='Top'; $actions.Height=96
$refresh=New-Button 'Refresh' 12 8 100 35; $resize=New-Button 'Resize / Extend' 120 8 150 35; $delete=New-Button 'Delete partition' 278 8 145 35; $scan=New-Button 'Scan C: (NTFS)' 431 8 145 35; $repair=New-Button 'Repair on reboot' 584 8 165 35; $logs=New-Button 'Logs' 757 8 80 35
$format=New-Button 'Format volume (NTFS)' 12 49 205 35
$clearDisk=New-Button 'Erase entire disk' 225 49 190 35
$clearDisk.ForeColor=[Drawing.Color]::DarkRed
$create=New-Button 'Create partition / initialize' 423 49 260 35
$actions.Controls.AddRange(@($refresh,$resize,$delete,$scan,$repair,$logs,$format,$clearDisk,$create))
$footer=New-Object Windows.Forms.Panel; $footer.Dock='Bottom'; $footer.Height=103; $footer.BackColor=[Drawing.Color]::FromArgb(231,237,245)
$pendingLabel=New-Text 'No pending operation' 15 10 720 27; $pendingLabel.Font=New-Object Drawing.Font('Segoe UI',11,[Drawing.FontStyle]::Bold); $footer.Controls.Add($pendingLabel)
$warn=New-Text 'Back up important files before resizing, deleting or repairing. Changes cannot be undone after Apply.' 15 48 975 42; $footer.Controls.Add($warn)
$apply=New-Button 'Apply' 800 8 105 34; $undo=New-Button 'Discard' 913 8 100 34; $footer.Controls.AddRange(@($apply,$undo))
$map=New-Object Windows.Forms.FlowLayoutPanel; $map.Dock='Bottom'; $map.Height=220; $map.FlowDirection='TopDown'; $map.WrapContents=$false; $map.AutoScroll=$true; $map.BackColor=[Drawing.Color]::White; $map.Padding=New-Object Windows.Forms.Padding(12)
$grid=New-Object Windows.Forms.DataGridView; $grid.Dock='Fill'; $grid.BackgroundColor=[Drawing.Color]::White; $grid.ReadOnly=$true; $grid.AllowUserToAddRows=$false; $grid.AllowUserToDeleteRows=$false; $grid.AllowUserToResizeRows=$false; $grid.SelectionMode='FullRowSelect'; $grid.MultiSelect=$false; $grid.RowHeadersVisible=$false; $grid.AutoSizeColumnsMode='Fill'; $grid.AutoGenerateColumns=$false
foreach($h in @('Disk','Partition','Drive','File system','Size','Free in volume','Type / status')) { [void]$grid.Columns.Add($h.Replace(' ','_'),$h) }
$form.Controls.Add($grid); $form.Controls.Add($map); $form.Controls.Add($footer); $form.Controls.Add($actions); $form.Controls.Add($header)
function Add-MapBlock($panel,[string]$label,[uint64]$size,[uint64]$total,[bool]$free,$r) {
    $b=New-Object Windows.Forms.Button; $b.Text=$label+"`n"+(GiB $size); $b.Width=[int][Math]::Max(85,([double]$size/[Math]::Max(1,[double]$total))*760); $b.Height=57; $b.Margin=New-Object Windows.Forms.Padding(2); $b.FlatStyle='Flat'; $b.BackColor=if($free){[Drawing.Color]::Gainsboro}else{[Drawing.Color]::FromArgb(199,220,248)}; $b.Tag=$r
    if ($null -ne $r) { $b.Add_Click({ param($sender,$e) foreach($row in $grid.Rows) { if ($row.Tag -and $row.Tag.Disk -eq $sender.Tag.Disk -and $row.Tag.Partition -eq $sender.Tag.Partition) { $grid.ClearSelection(); $row.Selected=$true; $grid.CurrentCell=$row.Cells[0]; break } } }) } else { $b.Enabled=$false }
    $panel.Controls.Add($b)
}
function Add-Gap($d,$bar,[uint64]$size) { if($size -lt 10MB){return}; [void]$grid.Rows.Add(@([string]$d.Number,'-','-','-',(GiB $size),'-','Unallocated / reserved gap')); Add-MapBlock $bar 'Gap' $size $d.Size $true $null }
function Refresh-Disks {
    $grid.Rows.Clear(); $map.SuspendLayout(); while($map.Controls.Count -gt 0){$c=$map.Controls[0];$map.Controls.RemoveAt(0);$c.Dispose()}
    try {
        foreach($d in @(Get-Disk | Sort-Object Number)) {
            $heading=New-Object Windows.Forms.Label; $heading.AutoSize=$true; $heading.Text=('Disk {0} | {1} | {2} | {3}' -f $d.Number,$d.FriendlyName,(GiB $d.Size),$d.PartitionStyle); $map.Controls.Add($heading)
            $bar=New-Object Windows.Forms.FlowLayoutPanel; $bar.AutoSize=$true; $bar.WrapContents=$false; $bar.FlowDirection='LeftToRight'; $map.Controls.Add($bar)
            [uint64]$pos=0
            foreach($p in @(Get-Partition -DiskNumber $d.Number -ErrorAction SilentlyContinue | Sort-Object Offset)) {
                if($p.Offset -gt $pos){ Add-Gap $d $bar ($p.Offset-$pos) }
                $v=Get-VolumeFor $p; $r=Snapshot $d $p; $letter=if([string]$p.DriveLetter -match '^[A-Z]$'){ $p.DriveLetter.ToString()+':' }else{'-'}
                $fs=if($v){[string]$v.FileSystem}else{'-'}; $free=if($v){GiB $v.SizeRemaining}else{'-'}; $status=[string]$p.Type; if($p.IsBoot){$status+=' / Windows'}; if($p.IsSystem){$status+=' / System'}
                $i=$grid.Rows.Add(@([string]$d.Number,[string]$p.PartitionNumber,$letter,$fs,(GiB $p.Size),$free,$status)); $grid.Rows[$i].Tag=$r
                Add-MapBlock $bar ("$letter $($p.Type)") $p.Size $d.Size $false $r
                $pos=[uint64][Math]::Max([double]$pos,[double]($p.Offset+$p.Size))
            }
            if($d.Size -gt $pos){Add-Gap $d $bar ($d.Size-$pos)}
        }
        $grid.ClearSelection()
    } finally { $map.ResumeLayout() }
}
function Input-Dialog([string]$caption,[string]$message,[string]$default) {
    $dialog=New-Object Windows.Forms.Form; $dialog.Text=$caption; $dialog.Size=New-Object Drawing.Size(650,285); $dialog.StartPosition='CenterParent'; $dialog.FormBorderStyle='FixedDialog'; $dialog.MaximizeBox=$false; $dialog.MinimizeBox=$false; $dialog.Font=$form.Font
    $l=New-Text $message 15 12 605 130; $dialog.Controls.Add($l); $box=New-Object Windows.Forms.TextBox; $box.SetBounds(15,153,595,27); $box.Text=$default; $dialog.Controls.Add($box)
    $ok=New-Button 'OK' 405 195 100 32; $ok.DialogResult='OK'; $cancel=New-Button 'Cancel' 512 195 100 32; $cancel.DialogResult='Cancel'; $dialog.Controls.AddRange(@($ok,$cancel)); $dialog.AcceptButton=$ok; $dialog.CancelButton=$cancel
    try { if($dialog.ShowDialog($form) -eq 'OK'){return $box.Text}; return $null } finally {$dialog.Dispose()}
}
function Disk-LayoutSignature($parts) {
    return (($parts | Sort-Object PartitionNumber | ForEach-Object {
        '{0}|{1}|{2}|{3}|{4}|{5}|{6}' -f $_.PartitionNumber,$_.Offset,$_.Size,$_.Guid,$_.DriveLetter,$_.GptType,(@($_.AccessPaths | Sort-Object) -join ',')
    }) -join ';')
}
function Check-DiskForErase($d) {
    if ($d.IsBoot -or $d.IsSystem -or $d.IsOffline -or $d.IsReadOnly -or [string]$d.HealthStatus -ne 'Healthy') {throw 'Boot/system, unhealthy, offline and read-only disks are protected.'}
    if ([string]$d.PartitionStyle -notin @('GPT','MBR')) {throw 'Only initialized GPT or MBR disks can be erased.'}
    if ([string]$d.BusType -notin @('USB','SATA','ATA','NVMe','SAS','File Backed Virtual','Virtual','SCSI')) {throw 'Unsupported disk bus type.'}
    if ([string]::IsNullOrWhiteSpace([string]$d.UniqueId)) {throw 'Disk has no verifiable unique identity.'}
    $same=@(Get-Disk | Where-Object { [string]$_.UniqueId -eq [string]$d.UniqueId })
    if ($same.Count -ne 1) {throw 'Disk identity is ambiguous.'}
    $os=@(Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop)
    if ($os.Count -ne 1 -or $os[0].DiskNumber -eq $d.Number) {throw 'Cannot erase the Windows disk or verify its location.'}
    $parts=@(Get-Partition -DiskNumber $d.Number -ErrorAction Stop)
    if ($parts.Count -eq 0) {throw 'No partitions to erase.'}
    foreach ($part in $parts) {
        if ($part.IsBoot -or $part.IsSystem -or $part.IsShadowCopy -or $part.IsReadOnly) {throw 'Disk contains a protected active system, boot or read-only partition.'}
        foreach ($path in @($part.AccessPaths)) {
            if ($path -and $path -notmatch '^[A-Za-z]:\\$' -and $path -notmatch '^\\\\\?\\Volume\{[0-9a-fA-F-]+\}\\$') {throw 'Disk has a nonstandard mount path. Erase blocked.'}
        }
    }
    $letters=@($parts | Where-Object { [string]$_.DriveLetter -match '^[A-Za-z]$' } | ForEach-Object { $_.DriveLetter.ToString()+':' })
    $pageFiles=@(Get-CimInstance Win32_PageFileUsage -ErrorAction Stop)+@(Get-CimInstance Win32_PageFileSetting -ErrorAction Stop)
    foreach ($page in $pageFiles) { foreach ($letter in $letters) { if ([string]$page.Name -like ($letter+'\*')) {throw 'Disk contains an active or configured page file.'} } }
    $reagent=Join-Path $env:SystemRoot 'System32\reagentc.exe'
    $reInfo=(& $reagent /info 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {throw 'Cannot verify Windows Recovery Environment (WinRE). Erase blocked.'}
    $locations=[regex]::Matches($reInfo,'(?i)harddisk(\d+)\\partition(\d+)')
    if ($locations.Count -eq 0) {throw 'Cannot establish the WinRE disk location. Erase blocked, even if WinRE is disabled.'}
    foreach ($loc in $locations) { if ([int]$loc.Groups[1].Value -eq $d.Number) {throw 'Disk contains a registered Windows recovery or image location. Erase blocked.'} }
    return @{Disk=$d; Parts=$parts; Layout=(Disk-LayoutSignature $parts)}
}
function Recheck-EraseTarget($target) {
    $d=Get-Disk -Number $target.Number -ErrorAction Stop
    if ([string]$d.UniqueId -ne $target.Id -or [uint64]$d.Size -ne $target.Size -or [string]$d.SerialNumber -ne $target.Serial) {throw 'Disk identity changed. Refresh and queue again.'}
    $state=Check-DiskForErase $d
    if ($state.Layout -cne $target.Layout) {throw 'Disk layout changed. Refresh and queue again.'}
    return $state
}
function Ensure-QueueEmpty { if($null -ne $script:pending){throw 'Apply or discard the existing operation before queuing another.'} }
$refresh.Add_Click({try { Refresh-Disks }catch{Fail $_.Exception.Message}})
$resize.Add_Click({try {
    Ensure-QueueEmpty; $r=Selected; $s=Recheck $r; Check-Allowed $s 'Resize'
    $bounds=Get-PartitionSupportedSize -DiskNumber $r.Disk -PartitionNumber $r.Partition
    $min=[Math]::Ceiling([double]$bounds.SizeMin/1MB); $max=[Math]::Floor([double]$bounds.SizeMax/1MB); $cur=[Math]::Floor([double]$r.Size/1MB)
    if($max -lt $min){throw 'No supported aligned resize range.'}
    $txt=Input-Dialog 'Resize partition' ("Disk $($r.Disk), partition $($r.Partition), $($r.Letter):`nCurrent: $(GiB $r.Size). Enter the NEW TOTAL size in MiB (not the amount to add).`nAllowed: $min to $max MiB. Maximum = $max.") ([string]$cur)
    if($null -eq $txt){return}; [uint64]$n=0; if(-not [uint64]::TryParse($txt,[ref]$n) -or $n -lt $min -or $n -gt $max){throw 'Size outside the supported range.'}; if($n -eq $cur){throw 'No change requested.'}
    [uint64]$bytes=$n*1MB; $script:pending=@{Action='Resize';Target=$r;Bytes=$bytes;Description="Resize $($r.Letter): from $(GiB $r.Size) to $(GiB $bytes) (Disk $($r.Disk))"}; Update-Pending
}catch{Fail $_.Exception.Message}})
$delete.Add_Click({try {
    Ensure-QueueEmpty; $r=Selected; $s=Recheck $r; Check-Allowed $s 'Delete'
    $script:pending=@{Action='Delete';Target=$r;Description="DELETE $($r.Letter): | Disk $($r.Disk), partition $($r.Partition) | $(GiB $r.Size)"}; Update-Pending
}catch{Fail $_.Exception.Message}})
$format.Add_Click({try {
    Ensure-QueueEmpty; $r=Selected; $s=Recheck $r; Check-Allowed $s 'Format'
    $script:pending=@{Action='Format';Target=$r;Description="FORMAT $($r.Letter): | Disk $($r.Disk), partition $($r.Partition) | $(GiB $r.Size)"}; Update-Pending
}catch{Fail $_.Exception.Message}})
$clearDisk.Add_Click({try {
    Ensure-QueueEmpty; $r=Selected; $selectedState=Recheck $r; $d=$selectedState.Disk; $state=Check-DiskForErase $d
    $target=@{Number=[int]$d.Number;Id=[string]$d.UniqueId;Serial=[string]$d.SerialNumber;Size=[uint64]$d.Size;Layout=$state.Layout;Name=[string]$d.FriendlyName;Count=$state.Parts.Count}
    $script:pending=@{Action='EraseDisk';Target=$target;Description="ERASE ENTIRE DISK $($d.Number) | $(GiB $d.Size) | $($state.Parts.Count) partitions"}; Update-Pending
}catch{Fail $_.Exception.Message}})
$undo.Add_Click({$script:pending=$null; Update-Pending})
$apply.Add_Click({try {
    if($null -eq $script:pending){return}; $op=$script:pending; $r=$op.Target
    if ($op.Action -eq 'EraseDisk') {
        $state=Recheck-EraseTarget $r
        $token="ERASE DISK $($r.Number)"
        $text=Input-Dialog 'Erase entire physical disk' ("ALL $($r.Count) partitions on Disk $($r.Number) will be removed, including EFI and recovery. $($r.Name), $(GiB $r.Size). This cannot be undone. Back up first. Type $token to confirm.") ''
        if ($text -cne $token) {return}
        if (-not (Confirm "Last confirmation: remove ALL partitions from Disk $($r.Number), $($r.Name), $(GiB $r.Size)? This is NOT a secure data sanitization operation.")) {return}
        $state=Recheck-EraseTarget $r
        Log ('START '+$op.Description)
        Clear-Disk -InputObject $state.Disk -RemoveData -RemoveOEM -Confirm:$false -ErrorAction Stop | Out-Null
        $after=Get-Disk -Number $r.Number -ErrorAction Stop
        if ([string]$after.UniqueId -ne $r.Id -or [string]$after.PartitionStyle -ne 'RAW') {throw 'Clear-Disk returned but RAW status or identity could not be verified. Inspect Disk Management before proceeding.'}
        Log ('SUCCESS '+$op.Description); $script:pending=$null; Update-Pending; Refresh-Disks
        Notice 'Disk is RAW (uninitialized). All partitions were removed. Use Create partition / initialize to create a new volume if desired.'
        return
    }
    $s=Recheck $r; Check-Allowed $s $op.Action
    if($op.Action -in @('Delete','Format')) {
        $verb=$op.Action.ToUpperInvariant(); $token="$verb $($r.Letter):"
        $text=Input-Dialog 'Permanent deletion' ("ALL files on this volume will be lost. Disk $($r.Disk), partition $($r.Partition), $(GiB $r.Size).`nBack up first. Type $token to confirm.") ''
        if($text -cne $token){return}
    } elseif(-not (Confirm ($op.Description+"`n`nConfirm you have a verified backup and wish to proceed."))){return}
    $s=Recheck $r; Check-Allowed $s $op.Action
    if($op.Action -eq 'Resize') {
        $b=Get-PartitionSupportedSize -DiskNumber $r.Disk -PartitionNumber $r.Partition
        if($op.Bytes -lt $b.SizeMin -or $op.Bytes -gt $b.SizeMax){throw 'Supported size changed; discard and requeue.'}
        Log ('START '+$op.Description); Resize-Partition -InputObject $s.Partition -Size $op.Bytes -ErrorAction Stop | Out-Null
    } elseif ($op.Action -eq 'Format') { Log ('START '+$op.Description); Format-Volume -InputObject $s.Volume -FileSystem NTFS -Confirm:$false -ErrorAction Stop | Out-Null } else { Log ('START '+$op.Description); Remove-Partition -InputObject $s.Partition -Confirm:$false -ErrorAction Stop | Out-Null }
    Log ('SUCCESS '+$op.Description); $script:pending=$null; Update-Pending; Refresh-Disks; Notice 'Windows reported that the operation completed. Review the refreshed layout.'
}catch{ $script:pending=$null; Update-Pending; try{Refresh-Disks}catch{}; Fail $_.Exception.Message }})
function Check-SystemVolume { if($env:SystemDrive -ne 'C:'){throw 'This preview supports repair only when Windows is installed on C:.'}; $v=Get-Volume -DriveLetter C; if([string]$v.FileSystem -ne 'NTFS'){throw 'C: is not NTFS.'} }
$scan.Add_Click({try{Check-SystemVolume; Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList '/k chkdsk C: /scan' -ErrorAction Stop; Log 'Opened C: online scan console.'}catch{Fail $_.Exception.Message}})
$repair.Add_Click({try{
    Check-SystemVolume
    if(-not (Confirm "This opens Windows CHKDSK with repair enabled. Back up your important files first. If Windows asks to schedule the check at the next restart, type Y (or the local-language equivalent) and press Enter. The app will not restart your PC. Continue?")){return}
    Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList '/k chkdsk C: /f' -ErrorAction Stop
    Log 'Opened C: CHKDSK /f console; user must confirm scheduling in console.'
}catch{Fail $_.Exception.Message}})
$logs.Add_Click({try{ if(-not (Test-Path -LiteralPath $script:logPath)){Log 'Log opened'}; Start-Process -FilePath "$env:SystemRoot\System32\notepad.exe" -ArgumentList ('"'+$script:logPath+'"') }catch{Fail $_.Exception.Message}})
. (Join-Path $PSScriptRoot 'PartitionCreation.ps1')
$create.Add_Click({try{Show-CreatePartition}catch{try{Refresh-Disks}catch{}; Fail $_.Exception.Message}})
$form.Add_Shown({Update-Pending; try{Refresh-Disks}catch{Fail $_.Exception.Message}})
$form.Add_FormClosing({param($sender,$e) if($script:pending -and -not (Confirm 'Discard the pending operation and exit?')){$e.Cancel=$true}})
[void]$form.ShowDialog(); $form.Dispose()
