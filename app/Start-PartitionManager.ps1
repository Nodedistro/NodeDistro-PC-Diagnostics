#requires -Version 5.1
#requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
$log = Join-Path $env:LOCALAPPDATA 'NodeDistro\PartitionManager\startup.log'
$transcribing = $false
$exitCode = 0
try {
    New-Item -ItemType Directory -Path (Split-Path -Parent $log) -Force | Out-Null
    try { Start-Transcript -Path $log -Force | Out-Null; $transcribing=$true } catch {}
    Import-Module Storage -ErrorAction Stop
    & (Join-Path $PSScriptRoot 'Diagnostics.ps1')
} catch {
    $exitCode=1
    try { Add-Content -LiteralPath $log -Value ($_ | Out-String) } catch {}
    Add-Type -AssemblyName System.Windows.Forms
    [void][Windows.Forms.MessageBox]::Show("NodeDistro could not start. $($_.Exception.Message) | Log: $log",'NodeDistro startup error','OK','Error')
} finally {
    if($transcribing){try{Stop-Transcript | Out-Null}catch{}}
}
exit $exitCode
