# UEFI media preview. No raw physical disk writes, disk formatting or partition deletion.
function Get-NDUsbTarget([string]$letter){
    if($letter -notmatch '^[D-Z]$'){throw 'Choose a removable USB drive letter D through Z.'}
    $p=@(Get-Partition -DriveLetter $letter -ErrorAction Stop)
    if($p.Count -ne 1){throw 'Cannot uniquely identify the target partition.'};$p=$p[0]
    $d=Get-Disk -Number $p.DiskNumber -ErrorAction Stop
    $v=Get-Volume -DriveLetter $letter -ErrorAction Stop
    if($d.BusType -ne 'USB' -or $d.IsBoot -or $d.IsSystem -or $d.IsOffline -or $d.IsReadOnly -or $p.IsBoot -or $p.IsSystem -or $p.IsReadOnly -or $p.IsHidden -or $d.HealthStatus -ne 'Healthy' -or $v.HealthStatus -ne 'Healthy'){throw 'Only healthy, writable, non-system USB media are eligible.'}
    if([string]::IsNullOrWhiteSpace([string]$d.UniqueId) -or [string]::IsNullOrWhiteSpace([string]$v.UniqueId)){throw 'USB identity unavailable.'}
    if(@(Get-Disk | Where-Object UniqueId -eq $d.UniqueId).Count -ne 1){throw 'Disk identity is ambiguous.'}
    $physical=@(Get-CimInstance Win32_DiskDrive -Filter ("Index="+$d.Number) -ErrorAction Stop)
    $logical=@(Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='"+$letter+":'") -ErrorAction Stop)
    if($physical.Count -ne 1 -or $physical[0].MediaType -notmatch 'Removable' -or $logical.Count -ne 1 -or $logical[0].DriveType -ne 2){throw 'Device does not report removable flash media. Fixed USB SSDs and HDDs are excluded.'}
    if($v.FileSystem -ne 'FAT32'){throw 'Native builder requires an already formatted FAT32 flash drive.'}
    if(@(Get-Partition -DiskNumber $d.Number -ErrorAction Stop).Count -ne 1){throw 'Native builder requires exactly one partition on the flash drive.'}
    if(@(Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop | Where-Object DiskNumber -eq $d.Number).Count){throw 'System disk blocked.'}
    if(@(Get-CimInstance Win32_PageFileUsage -ErrorAction Stop | Where-Object {$_.Name -like ($letter+':\*')}).Count){throw 'Page file volume blocked.'}
    return [pscustomobject]@{Letter=$letter;Root=($letter+':\');DiskNumber=$d.Number;DiskId=[string]$d.UniqueId;VolumeId=[string]$v.UniqueId;Offset=[uint64]$p.Offset;Size=[uint64]$p.Size;Free=[uint64]$v.SizeRemaining;Name=[string]$d.FriendlyName}
}
function Assert-NDUsbTarget($original){
    $now=Get-NDUsbTarget $original.Letter
    foreach($key in @('DiskNumber','DiskId','VolumeId','Offset','Size')){if($now.$key -cne $original.$key){throw 'USB target identity changed. Stop and inspect the device.'}}
    return $now
}
function Get-NDUsbCandidates{
    foreach($v in @(Get-Volume -ErrorAction Stop)){
        if([string]$v.DriveLetter -match '^[D-Z]$'){try{Get-NDUsbTarget ([string]$v.DriveLetter)}catch{}}
    }
}
function Select-NDUsbTarget{
    $targets=@(Get-NDUsbCandidates)
    if(-not $targets.Count){throw 'No eligible removable FAT32 USB flash drive found. Internal drives and fixed USB disks are excluded.'}
    $dlg=New-Object Windows.Forms.Form;$dlg.Text='Select removable USB flash drive';$dlg.Size=New-Object Drawing.Size(680,245);$dlg.StartPosition='CenterParent'
    $label=New-Object Windows.Forms.Label;$label.Text='Choose an empty FAT32 flash drive. Existing files will not be overwritten.';$label.SetBounds(15,15,630,48);$dlg.Controls.Add($label)
    $combo=New-Object Windows.Forms.ComboBox;$combo.DropDownStyle='DropDownList';$combo.SetBounds(15,75,630,30)
    foreach($t in $targets){[void]$combo.Items.Add(('{0}: | Disk {1} | {2} | {3:N1} GiB free' -f $t.Letter,$t.DiskNumber,$t.Name,($t.Free/1GB)))}
    $dlg.Controls.Add($combo)
    $ok=New-Object Windows.Forms.Button;$ok.Text='Continue';$ok.DialogResult='OK';$ok.SetBounds(415,140,110,35);$dlg.Controls.Add($ok)
    $cancel=New-Object Windows.Forms.Button;$cancel.Text='Cancel';$cancel.DialogResult='Cancel';$cancel.SetBounds(535,140,110,35);$dlg.Controls.Add($cancel);$dlg.CancelButton=$cancel
    try{if($dlg.ShowDialog($form) -eq 'OK' -and $combo.SelectedIndex -ge 0){return $targets[$combo.SelectedIndex]}}finally{$dlg.Dispose()}
}
function Assert-NDUsbEmpty($target){
    $existing=@(Get-ChildItem -LiteralPath $target.Root -Force -ErrorAction Stop | Where-Object {$_.Name -notin @('System Volume Information','$RECYCLE.BIN')})
    if($existing.Count){throw 'Flash drive is not empty. Back up and remove existing files separately. No automatic erase is performed.'}
}
function Copy-NDMediaFile($target,[string]$source,[string]$relative){
    [void](Assert-NDUsbTarget $target)
    if([IO.Path]::IsPathRooted($relative) -or $relative -match '(^|\\)\.\.?($|\\)' -or $relative.Contains(':')){throw 'Invalid media path.'}
    $dest=Join-Path $target.Root $relative
    $parent=[IO.Path]::GetDirectoryName($dest)
    [void][IO.Directory]::CreateDirectory($parent)
    for($dir=New-Object IO.DirectoryInfo($parent);$null -ne $dir;$dir=$dir.Parent){
        if($dir.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked destination directory blocked.'}
    }
    $s=[IO.File]::Open($source,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        $o=New-Object IO.FileStream($dest,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$s.CopyTo($o,1048576);$o.Flush($true)}finally{$o.Dispose()}
    }finally{$s.Dispose()}
    [void](Assert-NDUsbTarget $target)
    if((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -cne (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash){throw 'File verification failed. Do not boot this incomplete media.'}
}
function Invoke-NDUsbMedia{
    $iso=$null;$mounted=$false;$stage=$null
    try{
        $picker=New-Object Windows.Forms.OpenFileDialog;$picker.Filter='ISO images (*.iso)|*.iso';$picker.CheckFileExists=$true
        try{if($picker.ShowDialog($form) -ne 'OK'){return};$iso=$picker.FileName}finally{$picker.Dispose()}
        if($iso -notmatch '^[A-Za-z]:\\[^:]+$'){throw 'Use a local ISO file.'}
        $item=Get-Item -LiteralPath $iso -ErrorAction Stop
        if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Use a regular ISO file.'}
        $target=Select-NDUsbTarget;if(-not $target){return}
        [void](Assert-NDUsbTarget $target);Assert-NDUsbEmpty $target
        if(-not (Confirm-Action "Copy installation files from the selected ISO to empty removable flash drive $($target.Letter): ($($target.Name))? No formatting, partition changes, raw writes or file overwrites are allowed. Use only a trusted ISO.")){return}
        $form.UseWaitCursor=$true;$status.Text='Inspecting ISO...';$form.Refresh()
        $image=Get-DiskImage -ImagePath $iso -ErrorAction Stop
        if($image.Attached){throw 'Dismount the existing ISO first so ownership is clear.'}
        Mount-DiskImage -ImagePath $iso -StorageType ISO -Access ReadOnly -ErrorAction Stop | Out-Null;$mounted=$true
        $vol=@(Get-DiskImage -ImagePath $iso | Get-Volume -ErrorAction Stop)
        if($vol.Count -ne 1 -or [string]$vol[0].DriveLetter -notmatch '^[A-Z]$'){throw 'ISO must mount as one readable drive.'}
        $sourceRoot=[string]$vol[0].DriveLetter+':\'
        if($sourceRoot -eq $target.Root){throw 'ISO and target conflict.'}
        if(-not (Test-Path -LiteralPath (Join-Path $sourceRoot 'EFI\BOOT\BOOTX64.EFI') -PathType Leaf)){throw 'No x64 UEFI fallback boot file. Use the official ISO creation tool instead.'}
        if(-not (Test-Path -LiteralPath (Join-Path $sourceRoot 'sources\boot.wim') -PathType Leaf)){throw 'This native builder supports Windows x64 UEFI installation/recovery ISOs only. Linux hybrid ISOs need a compatible ISO writer.'}
        $all=@(Get-ChildItem -LiteralPath $sourceRoot -File -Recurse -Force -ErrorAction Stop)
        if(-not $all.Count){throw 'ISO contains no files.'}
        $plan=New-Object 'System.Collections.Generic.List[object]'
        foreach($file in $all){
            $relative=$file.FullName.Substring($sourceRoot.Length)
            if($file.Length -gt 4294967295){
                if($relative -ine 'sources\install.wim'){throw 'ISO contains a file too large for FAT32; use the external ISO writer.'}
                $stage=Join-Path $env:ProgramFiles ('NodeDistro-Media-'+[guid]::NewGuid().ToString('N'))
                [void][IO.Directory]::CreateDirectory($stage)
                $status.Text='Splitting Windows installation image...';$form.Refresh()
                Split-WindowsImage -ImagePath $file.FullName -SplitImagePath (Join-Path $stage 'install.swm') -FileSize 3800 -ErrorAction Stop | Out-Null
                $parts=@(Get-ChildItem -LiteralPath $stage -Filter 'install*.swm' -File -ErrorAction Stop)
                if(-not $parts.Count){throw 'Windows image split failed.'}
                foreach($part in $parts){if($part.Length -gt 4294967295){throw 'Split image still exceeds FAT32 maximum.'};$plan.Add([pscustomobject]@{Path=$part.FullName;Relative=('sources\'+$part.Name);Length=$part.Length})}
            }else{$plan.Add([pscustomobject]@{Path=$file.FullName;Relative=$relative;Length=$file.Length})}
        }
        $total=($plan | Measure-Object Length -Sum).Sum
        $fresh=Assert-NDUsbTarget $target;Assert-NDUsbEmpty $target
        if($fresh.Free -lt ($total+32MB)){throw 'Insufficient USB space.'}
        if(@($plan|Group-Object Relative|Where-Object Count -gt 1).Count){throw 'Duplicate destination paths in ISO.'}
        $n=0
        foreach($entry in $plan){$n++;$status.Text="Copying and verifying file $n of $($plan.Count)...";$form.Refresh();Copy-NDMediaFile $target $entry.Path $entry.Relative}
        [void](Assert-NDUsbTarget $target)
        $out.Text='Windows UEFI media files copied and SHA-256 verified. Boot compatibility is not yet tested; validate on an isolated test PC or VM. No disk was formatted or erased.'
        $status.Text='Media file verification complete'
    }catch{Show-Error ($_.Exception.Message+' Any partial output is not verified boot media.')}finally{
        if($mounted){try{Dismount-DiskImage -ImagePath $iso -ErrorAction Stop|Out-Null}catch{}}
        if($stage){try{Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction Stop}catch{}}
        $form.UseWaitCursor=$false
    }
}
function Show-NDUsbMedia{
    Clear-Tools;$title.Text='USB media creator'
    $out.Text=@'
NODEDISTRO USB MEDIA CREATOR - PREVIEW

Native builder: Windows x64 UEFI ISO, empty FAT32 removable USB flash drive.
Copies files without formatting or overwriting, splits large Windows WIM
files where supported, and verifies each file with SHA-256.

Only removable devices reporting USB and removable-media status are listed.
Internal SSDs, internal HDDs, system disks and fixed external USB disks
are blocked. Some genuine flash drives may not report removable status.

Linux hybrid ISO and other boot formats: use the official Rufus website.
External tools are independent; NodeDistro cannot enforce their target filter.
Do not select internal or external hard disks in external tools.

No universal ISO support, raw flash writer or verified boot test yet.
Back up the flash drive and use a trusted ISO.
'@
    Tool-Button 'Create Windows USB' {Invoke-NDUsbMedia}
    Tool-Button 'Eligible USB drives' {Standard-Tools;Show-Section 'Eligible removable FAT32 USB drives' {$t=@(Get-NDUsbCandidates);if($t.Count){$t|Select-Object Letter,DiskNumber,Name,@{n='Free GiB';e={[math]::Round($_.Free/1GB,2)}}|Format-Table -AutoSize}else{'No eligible removable flash drives detected.'}};Tool-Button 'Back' {Show-NDUsbMedia}}
    Tool-Button 'Linux ISO writer' {Open-Official 'https://rufus.ie/'}
}
Nav-Button 'USB media creator' {Show-NDUsbMedia}
