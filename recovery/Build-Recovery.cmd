@echo off
setlocal EnableExtensions DisableDelayedExpansion
if "%~1"=="" goto usage
if "%~2"=="" goto usage
if exist "%~1" (echo Work directory already exists.& exit /b 1)
if exist "%~2" (echo Output ISO already exists.& exit /b 1)
where copype.cmd >nul 2>&1 || (echo Run from the elevated ADK Deployment and Imaging Tools Environment.& exit /b 1)
where MakeWinPEMedia.cmd >nul 2>&1 || exit /b 1
call copype.cmd amd64 "%~1" || exit /b 1
set "MOUNT=%~1\mount"
dism /Mount-Image /ImageFile:"%~1\media\sources\boot.wim" /Index:1 /MountDir:"%MOUNT%" || exit /b 1
copy /y "%~dp0RecoveryMenu.cmd" "%MOUNT%\Windows\System32\NodeDistroRecovery.cmd" >nul || goto discard
(
 echo wpeinit
 echo call X:\Windows\System32\NodeDistroRecovery.cmd
) > "%MOUNT%\Windows\System32\startnet.cmd"
if errorlevel 1 goto discard
dism /Unmount-Image /MountDir:"%MOUNT%" /Commit || exit /b 1
if exist "%~2" (echo Output ISO already exists.& exit /b 1)
call MakeWinPEMedia.cmd /ISO "%~1" "%~2" || exit /b 1
echo Preview ISO created. Validate in an isolated virtual machine.
exit /b 0
:discard
dism /Unmount-Image /MountDir:"%MOUNT%" /Discard
exit /b 1
:usage
echo Usage: Build-Recovery.cmd "C:\new-winpe-work" "C:\new-recovery.iso"
exit /b 1
