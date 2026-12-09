#requires -Version 5.1
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root
$names=@('Start-PartitionManager.ps1','Diagnostics.ps1','PartitionManager.ps1','PartitionCreation.ps1','AdvancedTools.ps1','NativeTools.ps1','UsbMedia.ps1','Editions.ps1')
foreach($name in $names){
    $path=Join-Path $root "app\$name"
    if(-not (Test-Path -LiteralPath $path -PathType Leaf)){throw "Missing $name"}
    $tokens=$null; $errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw ("PowerShell parser errors in "+$name+": "+($errors | Out-String))}
}
Add-Type -Path (Join-Path $root 'app\ImageEngine.cs') -ErrorAction Stop
if([NDImageEngine]::Crc32([Text.Encoding]::ASCII.GetBytes('123456789'),9) -ne [uint32]3421780262){throw 'CRC32 self-test failed'}
$editionCatalog=Get-Content -LiteralPath (Join-Path $root 'app\Editions.json') -Raw | ConvertFrom-Json
if((@($editionCatalog.editions | ForEach-Object id) -join ',') -cne 'free,premium,business'){throw 'Edition catalog test failed'}
$dist=Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$exe=Join-Path $dist 'NodeDistro-PC-Diagnostics-x64.exe'
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if(-not (Test-Path $csc)){throw '.NET Framework compiler missing'}
$compilerArgs=@('/nologo','/target:winexe','/platform:x64','/optimize+','/reference:System.Windows.Forms.dll',"/out:$exe","/win32manifest:$root\installer\app.manifest")
foreach($name in ($names+@('ImageEngine.cs','GpuBenchmark.html','Editions.json'))){$compilerArgs+="/resource:$root\app\$name,$name"}
$compilerArgs+="$root\installer\Launcher.cs"
& $csc @compilerArgs
if($LASTEXITCODE -ne 0){throw "EXE compile failed: $LASTEXITCODE"}
$test=Start-Process -FilePath $exe -ArgumentList '--self-test' -Wait -PassThru
if($test.ExitCode -ne 0){throw "Embedded resources test failed: $($test.ExitCode)"}
$tools=Join-Path $root '.build-tools'
$env:DOTNET_ROLL_FORWARD='Major'
$wix=Join-Path $tools 'wix.exe'
if(-not (Test-Path $wix)){
    & dotnet tool install --tool-path $tools wix --version 4.0.5
    if($LASTEXITCODE -ne 0){throw 'WiX tool installation failed'}
}
$msi=Join-Path $dist 'NodeDistro-PC-Diagnostics-x64.msi'
& $wix build "$root\installer\Package.wxs" -arch x64 -d "ExePath=$exe" -o $msi
if($LASTEXITCODE -ne 0){throw "MSI compile failed: $LASTEXITCODE"}
if(-not (Test-Path $msi)){throw 'MSI missing'}
Get-Item $exe,$msi | ForEach-Object { $hash=(Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant(); "$hash  $($_.Name)" } | Set-Content -Encoding ASCII (Join-Path $dist 'SHA256SUMS.txt')
Write-Host "Packages built in $dist"
