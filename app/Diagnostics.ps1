#requires -Version 5.1
#requires -RunAsAdministrator
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
Import-Module Storage -ErrorAction Stop
$root=$PSScriptRoot
$form=New-Object Windows.Forms.Form
$form.Text='NodeDistro PC Diagnostics | 0.7 Preview'; $form.StartPosition='CenterScreen'; $form.Size=New-Object Drawing.Size(1160,780); $form.MinimumSize=New-Object Drawing.Size(920,600); $form.Font=New-Object Drawing.Font('Segoe UI',10); $form.BackColor=[Drawing.Color]::FromArgb(240,244,249)
$nav=New-Object Windows.Forms.FlowLayoutPanel; $nav.Dock='Left'; $nav.Width=245; $nav.FlowDirection='TopDown'; $nav.WrapContents=$false; $nav.AutoScroll=$true; $nav.Padding=New-Object Windows.Forms.Padding(12); $nav.BackColor=[Drawing.Color]::FromArgb(21,33,54)
$head=New-Object Windows.Forms.Label; $head.Text="NODEDISTRO`r`nPC DIAGNOSTICS"; $head.Width=214; $head.Height=80; $head.ForeColor=[Drawing.Color]::White; $head.Font=New-Object Drawing.Font('Segoe UI',17,[Drawing.FontStyle]::Bold); $nav.Controls.Add($head)
$main=New-Object Windows.Forms.Panel; $main.Dock='Fill'; $main.Padding=New-Object Windows.Forms.Padding(20)
$title=New-Object Windows.Forms.Label; $title.Dock='Top'; $title.Height=46; $title.Font=New-Object Drawing.Font('Segoe UI',21,[Drawing.FontStyle]::Bold); $title.Text='Overview'
$status=New-Object Windows.Forms.Label; $status.Dock='Bottom'; $status.Height=35; $status.Text='Ready | Local diagnostics only | Preview'
$out=New-Object Windows.Forms.RichTextBox; $out.Dock='Fill'; $out.ReadOnly=$true; $out.BackColor=[Drawing.Color]::White; $out.Font=New-Object Drawing.Font('Consolas',10); $out.WordWrap=$false; $out.DetectUrls=$false
$toolbar=New-Object Windows.Forms.FlowLayoutPanel; $toolbar.Dock='Top'; $toolbar.Height=48; $toolbar.WrapContents=$false
$main.Controls.Add($out);$main.Controls.Add($status);$main.Controls.Add($toolbar);$main.Controls.Add($title);$form.Controls.Add($main);$form.Controls.Add($nav)
function Show-Error([string]$m){[void][Windows.Forms.MessageBox]::Show($form,$m,'NodeDistro | Error','OK','Error')}
function Confirm-Action([string]$m){return ([Windows.Forms.MessageBox]::Show($form,$m,'NodeDistro | Confirm','YesNo','Warning','Button2') -eq 'Yes')}
function Show-Section([string]$name,[scriptblock]$code){
    $title.Text=$name; $status.Text='Collecting information...'; $form.UseWaitCursor=$true; $out.Text='Collecting information...'; $form.Refresh()
    try{$out.Text=(& $code | Out-String -Width 180);$status.Text='Collection finished | Unsupported readings may be unavailable'}catch{$out.Text='Collection error: '+$_.Exception.Message;$status.Text='Collection failed'}finally{$form.UseWaitCursor=$false}
}
function Block([string]$label,[scriptblock]$body){ "`r`n=== $label ==="; try{& $body | Out-String -Width 170}catch{'Unavailable: '+$_.Exception.Message} }
function Inventory {
    Block 'Windows' {Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,OSArchitecture,LastBootUpTime | Format-List}
    Block 'CPU' {Get-CimInstance Win32_Processor | Select-Object Name,NumberOfCores,NumberOfLogicalProcessors,MaxClockSpeed | Format-List}
    Block 'Memory' {Get-CimInstance Win32_PhysicalMemory | Select-Object DeviceLocator,Manufacturer,@{n='Capacity GiB';e={[math]::Round($_.Capacity/1GB,2)}},Speed,ConfiguredClockSpeed | Format-Table -AutoSize}
    Block 'Graphics' {Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,CurrentHorizontalResolution,CurrentVerticalResolution | Format-Table -AutoSize}
    Block 'Motherboard and firmware' {Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer,Product | Format-List; Get-CimInstance Win32_BIOS | Select-Object Manufacturer,SMBIOSBIOSVersion,ReleaseDate | Format-List}
}
function Storage-Report {
    Block 'Physical disks' {Get-Disk | Select-Object Number,FriendlyName,BusType,PartitionStyle,HealthStatus,OperationalStatus,@{n='Size GiB';e={[math]::Round($_.Size/1GB,2)}} | Format-Table -AutoSize}
    Block 'Volumes' {Get-Volume | Select-Object DriveLetter,FileSystemLabel,FileSystem,HealthStatus,@{n='Size GiB';e={[math]::Round($_.Size/1GB,2)}},@{n='Free GiB';e={[math]::Round($_.SizeRemaining/1GB,2)}} | Format-Table -AutoSize}
    foreach($disk in @(Get-PhysicalDisk -ErrorAction Stop)){
        Block ("Reliability counters: "+$disk.FriendlyName) { $r=$disk | Get-StorageReliabilityCounter -ErrorAction Stop; if($null -eq $r){'No counters returned.'}else{$r | Select-Object Temperature,TemperatureMax,Wear,PowerOnHours,ReadErrorsTotal,ReadErrorsUncorrected,WriteErrorsTotal,WriteErrorsUncorrected | Format-List} }
    }
    'Blank values mean the storage controller did not provide a reading; they do not mean zero or healthy.'
}
function Performance-Report {
    Block 'Memory usage snapshot' { $o=Get-CimInstance Win32_OperatingSystem; [pscustomobject]@{TotalGiB=[math]::Round($o.TotalVisibleMemorySize/1MB,2);AvailableGiB=[math]::Round($o.FreePhysicalMemory/1MB,2);UsedPercent=[math]::Round(100*(1-$o.FreePhysicalMemory/$o.TotalVisibleMemorySize),1)} | Format-List }
    Block 'CPU load snapshot' {Get-CimInstance Win32_Processor | Select-Object Name,LoadPercentage | Format-Table -AutoSize}
    Block 'Processes by memory usage' {Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 20 ProcessName,Id,@{n='Memory MiB';e={[math]::Round($_.WorkingSet64/1MB,1)}} | Format-Table -AutoSize}
}
function Network-Report {
    Block 'Network adapter status' {Get-NetAdapter | Select-Object Name,InterfaceDescription,Status,LinkSpeed | Format-Table -AutoSize}
    Block 'Network adapter counters' {Get-NetAdapterStatistics | Select-Object Name,ReceivedBytes,SentBytes,ReceivedPacketErrors,OutboundPacketErrors | Format-Table -AutoSize}
    Block 'DNS client service' {Get-Service Dnscache | Select-Object Name,Status | Format-List}
}
function Event-Report {
    foreach($log in @('System','Application')){
        Block "$log errors and critical events (last 7 days; up to 40)" {try{Get-WinEvent -FilterHashtable @{LogName=$log;Level=1,2;StartTime=(Get-Date).AddDays(-7)} -MaxEvents 40 -ErrorAction Stop | Select-Object TimeCreated,ProviderName,Id,LevelDisplayName | Format-Table -AutoSize}catch{ 'No matching events returned or log unavailable: '+$_.Exception.Message }}
    }
    'Event IDs are clues, not diagnoses. Not every error requires repair.'
}
function Device-Report {
    Block 'Devices reporting a problem' {$bad=@(Get-CimInstance Win32_PnPEntity | Where-Object {$null -ne $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 0}); if($bad.Count -eq 0){'No problem codes reported.'}else{$bad | Select-Object Name,Status,ConfigManagerErrorCode | Format-Table -AutoSize}}
    Block 'Display drivers' {Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,DriverDate | Format-Table -AutoSize}
    Block 'Battery' {$b=@(Get-CimInstance Win32_Battery);if($b.Count -eq 0){'No battery detected.'}else{$b | Select-Object Name,EstimatedChargeRemaining,BatteryStatus | Format-Table -AutoSize}}
}
function Security-Report {
    Block 'Windows Defender status (if available)' {Get-MpComputerStatus | Select-Object AntivirusEnabled,RealTimeProtectionEnabled,AntivirusSignatureLastUpdated,QuickScanEndTime | Format-List}
    Block 'Firewall profiles' {Get-NetFirewallProfile | Select-Object Name,Enabled | Format-Table -AutoSize}
    Block 'Secure Boot' {if(Confirm-SecureBootUEFI){'Enabled'}else{'Disabled'}}
    Block 'TPM' {Get-Tpm | Select-Object TpmPresent,TpmReady | Format-List}
    'Other antivirus products and unsupported firmware may cause unavailable readings.'
}
function Open-Console([string]$command,[string]$warning){if($warning -and -not (Confirm-Action $warning)){return};try{Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList ('/k '+$command) -ErrorAction Stop}catch{Show-Error $_.Exception.Message}}
function Open-Native([string]$name){try{if($name.EndsWith('.msc')){Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\mmc.exe') -ArgumentList ('"'+(Join-Path $env:SystemRoot ('System32\'+$name))+'"') -ErrorAction Stop}else{Start-Process -FilePath (Join-Path $env:SystemRoot ('System32\'+$name)) -ErrorAction Stop}}catch{Show-Error $_.Exception.Message}}
function Nav-Button([string]$label,[scriptblock]$handler){$b=New-Object Windows.Forms.Button;$b.Text=$label;$b.Width=214;$b.Height=40;$b.FlatStyle='Flat';$b.FlatAppearance.BorderSize=0;$b.BackColor=[Drawing.Color]::FromArgb(38,58,84);$b.ForeColor=[Drawing.Color]::White;$b.TextAlign='MiddleLeft';$b.Margin=New-Object Windows.Forms.Padding(0,3,0,3);$b.Add_Click($handler);$nav.Controls.Add($b)}
function Tool-Button([string]$label,[scriptblock]$handler){$b=New-Object Windows.Forms.Button;$b.Text=$label;$b.AutoSize=$true;$b.Height=34;$b.Add_Click($handler);$toolbar.Controls.Add($b)}
function Clear-Tools {while($toolbar.Controls.Count -gt 0){$c=$toolbar.Controls[0];$toolbar.Controls.RemoveAt(0);$c.Dispose()}}
function Standard-Tools {Clear-Tools;Tool-Button 'Export current report' { $dlg=New-Object Windows.Forms.SaveFileDialog;$dlg.Filter='Text report (*.txt)|*.txt';$dlg.FileName='NodeDistro-Diagnostics.txt';try{if($dlg.ShowDialog($form) -eq 'OK'){[IO.File]::WriteAllText($dlg.FileName,"NodeDistro PC Diagnostics 0.7`r`n$($title.Text)`r`n$(Get-Date)`r`n`r`n$($out.Text)",[Text.Encoding]::UTF8);$status.Text='Report saved locally'}}catch{Show-Error $_.Exception.Message}finally{$dlg.Dispose()} };Tool-Button 'Copy report' {try{if($out.Text){[Windows.Forms.Clipboard]::SetText($out.Text)}}catch{Show-Error $_.Exception.Message}}}
function Overview {Standard-Tools;Show-Section 'PC overview' {Inventory}}
Nav-Button 'Overview / hardware' {Overview}
Nav-Button 'Partition manager' {try{Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "'+(Join-Path $root 'PartitionManager.ps1')+'"') -WorkingDirectory $root -Wait -ErrorAction Stop}catch{Show-Error $_.Exception.Message}}
Nav-Button 'Storage health' {Standard-Tools;Show-Section 'Storage health' {Storage-Report}}
Nav-Button 'Performance' {Standard-Tools;Show-Section 'Performance snapshot' {Performance-Report};Tool-Button 'Task Manager' {Open-Native 'Taskmgr.exe'}}
Nav-Button 'Network diagnostics' {Standard-Tools;Show-Section 'Network diagnostics' {Network-Report}}
Nav-Button 'Devices and drivers' {Standard-Tools;Show-Section 'Devices and drivers' {Device-Report};Tool-Button 'Device Manager' {Open-Native 'devmgmt.msc'}}
Nav-Button 'Windows event logs' {Standard-Tools;Show-Section 'Recent Windows events' {Event-Report};Tool-Button 'Event Viewer' {Open-Native 'eventvwr.exe'}}
Nav-Button 'Security status' {Standard-Tools;Show-Section 'Security status' {Security-Report}}
Nav-Button 'Windows repair center' {Clear-Tools;$title.Text='Windows repair center';$out.Text=@'
NODEDISTRO REPAIR CENTER

SFC verify: check Windows protected system files without repairing.
DISM scan: examine the Windows component store for corruption.
Repair Windows: DISM RestoreHealth, then SFC if DISM succeeds.
Memory test: opens Windows Memory Diagnostic; choose a time to restart.

Each command runs in a separate Windows console, with native output.
No repair or restart occurs on opening this page.
Back up files before repairs. Save all work before scheduling a reboot.
For file-system checks and C: repair on restart, open Partition manager.
These tools cannot repair failing hardware or guarantee data recovery.
'@;Tool-Button 'SFC verify' {Open-Console 'sfc /verifyonly' ''};Tool-Button 'DISM scan' {Open-Console 'DISM.exe /Online /Cleanup-Image /ScanHealth' ''};Tool-Button 'Repair Windows' {Open-Console 'DISM.exe /Online /Cleanup-Image /RestoreHealth && sfc /scannow' 'This modifies Windows system components and may download repair files. Confirm your backup is ready and continue?'};Tool-Button 'Memory test' {if(Confirm-Action 'Save your work before using Windows Memory Diagnostic. It may restart your PC only if you select that option. Open it?'){Open-Native 'MdSched.exe'}};$status.Text='Select a diagnostic or repair tool'}
Nav-Button 'Full diagnostic report' {Standard-Tools;Show-Section 'Full diagnostic report' {Inventory;Storage-Report;Performance-Report;Network-Report;Device-Report;Security-Report;Event-Report}}
. (Join-Path $PSScriptRoot 'AdvancedTools.ps1')
. (Join-Path $PSScriptRoot 'NativeTools.ps1')
. (Join-Path $PSScriptRoot 'UsbMedia.ps1')
. (Join-Path $PSScriptRoot 'Editions.ps1')
$form.Add_Shown({Overview});[void]$form.ShowDialog();$form.Dispose()
