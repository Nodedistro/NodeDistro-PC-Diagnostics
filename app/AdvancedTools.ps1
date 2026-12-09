# Advanced preview tools. Loaded into the diagnostics UI.
$script:ndVersion=[version]'0.6.0'
$script:ndReleaseUrl='https://github.com/Nodedistro/NodeDistro-PC-Diagnostics/releases'
$script:ndVersionUrl='https://nodedistro.github.io/NodeDistro-PC-Diagnostics/version.json'
$script:ndUpdateText='Not checked yet.'
function Open-Official([string]$url){
    try{Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList $url -ErrorAction Stop}catch{Show-Error $_.Exception.Message}
}
function Check-NDUpdate {
    try{
        $response=Invoke-WebRequest -Uri $script:ndVersionUrl -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 -ErrorAction Stop
        if($response.Content.Length -gt 4096){throw 'Unexpected update response.'}
        $data=$response.Content | ConvertFrom-Json
        if([string]$data.version -notmatch '^\d{1,4}\.\d{1,4}\.\d{1,4}$'){throw 'Invalid release version.'}
        $remote=[version]$data.version
        if($remote -gt $script:ndVersion){$script:ndUpdateText="New preview available: $remote. Open the official release page to review it. No automatic installation."}
        else{$script:ndUpdateText="Installed preview $script:ndVersion; published preview $remote. No newer version reported."}
    }catch{$script:ndUpdateText='Update check unavailable. The site may require authorized access. Open the official releases page manually.'}
    if($title.Text -eq 'Application updates'){$out.Text="Installed version: $script:ndVersion`r`n`r`n$script:ndUpdateText`r`n`r`nUnsigned previews are never downloaded or installed automatically. Use the official release page, verify the checksums and publisher, and close the app before installing an upgrade."}
    elseif($script:ndUpdateText.StartsWith('New preview')){$status.Text=$script:ndUpdateText}
}
function Show-NDUpdates{
    Clear-Tools;$title.Text='Application updates'
    $out.Text="Installed version: $script:ndVersion`r`n`r`n$script:ndUpdateText`r`n`r`nUpdate checks read a small HTTPS release manifest. No local diagnostic data is submitted. Unsigned installers require manual review."
    Tool-Button 'Check now' {Check-NDUpdate}
    Tool-Button 'Official releases' {Open-Official $script:ndReleaseUrl}
}
function Get-NDTemperatures{
    $rows=New-Object 'System.Collections.Generic.List[object]'
    try{
        foreach($d in @(Get-PhysicalDisk -ErrorAction Stop)){
            try{$r=$d | Get-StorageReliabilityCounter -ErrorAction Stop
                if($null -ne $r.Temperature -and [double]$r.Temperature -gt 0 -and [double]$r.Temperature -lt 150){
                    $rows.Add([pscustomobject]@{Source='Windows storage';Sensor=$d.FriendlyName;Celsius=[math]::Round([double]$r.Temperature,1)})
                }
            }catch{}
        }
    }catch{}
    try{
        foreach($s in @(Get-CimInstance -Namespace 'root\LibreHardwareMonitor' -ClassName Sensor -Filter "SensorType='Temperature'" -OperationTimeoutSec 2 -ErrorAction Stop)){
            if($null -ne $s.Value -and [double]$s.Value -gt 0 -and [double]$s.Value -lt 150){
                $rows.Add([pscustomobject]@{Source='LibreHardwareMonitor';Sensor=("$($s.Identifier) $($s.Name)");Celsius=[math]::Round([double]$s.Value,1)})
            }
        }
    }catch{}
    try{
        foreach($s in @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSAcpi_ThermalZoneTemperature -OperationTimeoutSec 2 -ErrorAction Stop)){
            $c=[double]$s.CurrentTemperature/10-273.15
            if($c -gt 0 -and $c -lt 150){$rows.Add([pscustomobject]@{Source='ACPI zone (not CPU core)';Sensor=$s.InstanceName;Celsius=[math]::Round($c,1)})}
        }
    }catch{}
    return $rows.ToArray()
}
function Show-NDMonitor{
    $window=New-Object Windows.Forms.Form
    $window.Text='NodeDistro | Live temperature monitor';$window.StartPosition='CenterParent';$window.Size=New-Object Drawing.Size(870,570);$window.MinimumSize=New-Object Drawing.Size(600,400)
    $info=New-Object Windows.Forms.Label;$info.Dock='Top';$info.Height=65;$info.Text='Live readings every 5 seconds while this window is open. CPU/GPU sensors require a supported external LibreHardwareMonitor WMI provider. ACPI zones are not CPU package temperatures. Missing readings are not proof of safe temperatures.'
    $info.Padding=New-Object Windows.Forms.Padding(10)
    $grid=New-Object Windows.Forms.DataGridView;$grid.Dock='Fill';$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.AutoSizeColumnsMode='Fill';$grid.RowHeadersVisible=$false
    foreach($h in @('Source','Sensor','Current C','Session peak C')){[void]$grid.Columns.Add($h.Replace(' ','_'),$h)}
    $bottom=New-Object Windows.Forms.Label;$bottom.Dock='Bottom';$bottom.Height=35
    $window.Controls.Add($grid);$window.Controls.Add($info);$window.Controls.Add($bottom)
    $peaks=@{}
    $timer=New-Object Windows.Forms.Timer;$timer.Interval=5000
    $refresh={
        $timer.Stop()
        try{
            $grid.Rows.Clear()
            $readings=@(Get-NDTemperatures)
            foreach($r in $readings){
                $key=$r.Source+'|'+$r.Sensor
                if(-not $peaks.ContainsKey($key) -or $r.Celsius -gt $peaks[$key]){$peaks[$key]=$r.Celsius}
                [void]$grid.Rows.Add(@([string]$r.Source,[string]$r.Sensor,[string]$r.Celsius,[string]$peaks[$key]))
            }
            $bottom.Text=if($readings.Count){'Updated '+(Get-Date -Format T)+' | Read-only sensor data'}else{'No supported temperature readings available.'}
        }catch{$bottom.Text='Sensor query failed: '+$_.Exception.Message}finally{if(-not $window.IsDisposed){$timer.Start()}}
    }
    $timer.Add_Tick($refresh);$window.Add_Shown($refresh);$window.Add_FormClosing({$timer.Stop()})
    try{[void]$window.ShowDialog($form)}finally{$timer.Stop();$timer.Dispose();$window.Dispose()}
}
function Invoke-NDHashBenchmark{
    $buffer=New-Object byte[] (4MB)
    $rng=New-Object Security.Cryptography.RNGCryptoServiceProvider
    try{$rng.GetBytes($buffer)}finally{$rng.Dispose()}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
        [void]$sha.ComputeHash($buffer)
        $sw=[Diagnostics.Stopwatch]::StartNew()
        $count=0
        while($count -lt 64 -and $sw.Elapsed.TotalSeconds -lt 3){[void]$sha.ComputeHash($buffer);$count++}
        $sw.Stop()
        [pscustomobject]@{Test='Single-thread SHA-256 throughput';DataMiB=4*$count;Seconds=[math]::Round($sw.Elapsed.TotalSeconds,3);MiBPerSecond=[math]::Round((4*$count)/[math]::Max(0.000001,$sw.Elapsed.TotalSeconds),1);Note='Short managed cryptographic workload; not a universal CPU score.'}|Format-List
    }finally{$sha.Dispose()}
}
function Show-NDBenchmarks{
    Clear-Tools;$title.Text='CPU and graphics benchmarks'
    $out.Text=@'
NODEDISTRO BENCHMARKS

CPU quick test: a short, bounded SHA-256 computation in memory.
CPU WinSAT: native Windows processor assessment, where available.
Graphics WinSAT: legacy desktop graphics assessment, where available.

Results vary with power mode, background work and driver support.
WebGL 2: bounded browser shader test with GPU timing when supported.
Legacy Windows graphics assessments and WebGL tests are not gaming FPS tests.
Unsupported or unsuccessful assessments must not be treated as scores.
Save your work, and do not benchmark a machine with cooling or stability issues.
'@
    Tool-Button 'CPU quick test' {Standard-Tools;Show-Section 'CPU quick benchmark' {Invoke-NDHashBenchmark};Tool-Button 'Back to benchmarks' {Show-NDBenchmarks}}
    Tool-Button 'CPU WinSAT' {if(Test-Path (Join-Path $env:SystemRoot 'System32\winsat.exe')){Open-Console 'winsat cpu -encryption' 'Run the Windows CPU assessment? It temporarily increases CPU load.'}else{Show-Error 'WinSAT is not available.'}}
    Tool-Button 'WebGL 2 benchmark' {try{Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"'+(Join-Path $PSScriptRoot 'GpuBenchmark.html')+'"')}catch{Show-Error $_.Exception.Message}}
    Tool-Button 'Graphics WinSAT' {if(Test-Path (Join-Path $env:SystemRoot 'System32\winsat.exe')){Open-Console 'winsat dwm' 'Run the legacy Windows desktop graphics assessment? It may be unsupported on this Windows version.'}else{Show-Error 'WinSAT is not available.'}}
}
function Read-NDImageHeader{
    param([string]$Path)
    # Inspect only ordinary disk image files, never live devices.
    if($Path -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetExtension($Path) -notin @('.img','.dd','.raw')){throw 'Choose a local raw disk image (.img, .dd, .raw).'}
    $item=Get-Item -LiteralPath $Path -ErrorAction Stop
    if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Choose a regular image file, not a link or directory.'}
    $stream=[IO.File]::Open($item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{
        "Image size: $($stream.Length) bytes"
        'Read-only GPT signature inspection; no partition table is written.'
        foreach($sector in @(512,4096)){
            if($stream.Length -lt 2*$sector -or $stream.Length % $sector -ne 0){continue}
            $last=[uint64]($stream.Length/$sector-1)
            foreach($location in @([uint64]1,$last)){
                $stream.Position=[long]($location*$sector)
                $buf=New-Object byte[] $sector
                $read=$stream.Read($buf,0,$buf.Length)
                if($read -ne $sector -or [Text.Encoding]::ASCII.GetString($buf,0,8) -cne 'EFI PART'){continue}
                $headerSize=[BitConverter]::ToUInt32($buf,12)
                $current=[BitConverter]::ToUInt64($buf,24)
                $other=[BitConverter]::ToUInt64($buf,32)
                if($headerSize -lt 92 -or $headerSize -gt $sector -or $current -ne $location -or $other -gt $last -or $other -eq $current){continue}
                $firstUsable=[BitConverter]::ToUInt64($buf,40)
                $lastUsable=[BitConverter]::ToUInt64($buf,48)
                if($firstUsable -gt $lastUsable -or $lastUsable -gt $last){continue}
                [pscustomobject]@{SectorBytes=$sector;HeaderLBA=$current;OtherHeaderLBA=$other;FirstUsableLBA=$firstUsable;LastUsableLBA=$lastUsable;EntryArrayLBA=[BitConverter]::ToUInt64($buf,72);EntryCount=[BitConverter]::ToUInt32($buf,80);EntrySize=[BitConverter]::ToUInt32($buf,84);Status='Plausible signature only; CRC and entries not verified'}|Format-List
            }
        }
        'Absence of a plausible header does not prove no partitions can be recovered. Use a dedicated recovery tool on a copy; do not initialize or format the original.'
    }finally{$stream.Dispose()}
}
function Show-NDRecovery{
    Clear-Tools;$title.Text='Recovery workspace'
    $out.Text=@'
NODEDISTRO RECOVERY WORKSPACE

Clone or image a physical disk: use Rescuezilla in a separate boot environment.
Move partitions: use GParted Live while the affected volumes are offline.
Deleted partition recovery: inspect a raw image or use TestDisk on a copy.
Windows recovery USB: open the native Windows Recovery Drive wizard.

NodeDistro does not yet implement native cloning, partition relocation,
partition-table restoration, or a custom bootable ISO. The external tools
are separate projects; use official releases and review their documentation.

A failing drive needs careful recovery, not repair or formatting.
Back up important data and use a separate destination before recovery.
The Windows recovery wizard erases the chosen USB drive if you proceed.
No media is written or external utility downloaded by opening this page.
'@
    Tool-Button 'Inspect disk image' {
        $dlg=New-Object Windows.Forms.OpenFileDialog;$dlg.Filter='Raw disk images (*.img;*.dd;*.raw)|*.img;*.dd;*.raw';$dlg.CheckFileExists=$true
        try{if($dlg.ShowDialog($form) -eq 'OK'){$path=$dlg.FileName;Standard-Tools;Show-Section 'Read-only GPT image inspection' {Read-NDImageHeader -Path $path};Tool-Button 'Back to recovery' {Show-NDRecovery}}}finally{$dlg.Dispose()}
    }
    Tool-Button 'Clone / image' {Open-Official 'https://rescuezilla.com/download'}
    Tool-Button 'Move partitions' {Open-Official 'https://gparted.org/livecd.php'}
    Tool-Button 'Recover partitions' {Open-Official 'https://www.cgsecurity.org/wiki/TestDisk'}
    Tool-Button 'Recovery USB' {
        if(Confirm-Action 'Open the Windows Recovery Drive wizard? It requires a USB drive and will erase the selected USB only if you proceed in the wizard. Back up its contents first.'){
            $native=Join-Path $env:SystemRoot 'System32\RecoveryDrive.exe'
            if(Test-Path -LiteralPath $native){Open-Native 'RecoveryDrive.exe'}else{Show-Error 'Windows Recovery Drive is unavailable on this system.'}
        }
    }
}
Nav-Button 'Benchmarks' {Show-NDBenchmarks}
Nav-Button 'Live temperatures' {Show-NDMonitor}
Nav-Button 'Recovery workspace' {Show-NDRecovery}
Nav-Button 'Application updates' {Show-NDUpdates}
$script:ndUpdateTimer=New-Object Windows.Forms.Timer
$script:ndUpdateTimer.Interval=1500
$script:ndUpdateTimer.Add_Tick({$script:ndUpdateTimer.Stop();Check-NDUpdate})
$form.Add_Shown({$script:ndUpdateTimer.Start()})
$form.Add_FormClosing({$script:ndUpdateTimer.Stop();$script:ndUpdateTimer.Dispose()})
