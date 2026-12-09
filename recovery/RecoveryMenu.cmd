@echo off
title NodeDistro Recovery Environment
:menu
cls
echo NODEDISTRO RECOVERY ENVIRONMENT - PREVIEW
echo 1. List visible volumes
echo 2. Show Windows PE system information
echo 3. Return to Windows PE command prompt
choice /c 123 /n /m "Select: "
if errorlevel 3 exit /b
if errorlevel 2 (ver& echo Architecture: %PROCESSOR_ARCHITECTURE%& pause& goto menu)
if errorlevel 1 (
  echo list volume>"%TEMP%\nd-volume-list.txt"
  diskpart /s "%TEMP%\nd-volume-list.txt"
  del "%TEMP%\nd-volume-list.txt"
  pause
  goto menu
)
goto menu
