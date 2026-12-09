@echo off
setlocal
set "NDPM_RUNNER=%~dp0Start-PartitionManager.ps1"
if not exist "%NDPM_RUNNER%" (
  echo Missing application files.
  pause
  exit /b 1
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "$ErrorActionPreference='Stop'; try { $arg = '-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File ' + [char]34 + $env:NDPM_RUNNER + [char]34; $p=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -Verb RunAs -ArgumentList $arg -Wait -PassThru; exit $p.ExitCode } catch { Write-Host $_.Exception.Message; exit 1 }"
if errorlevel 1 pause
