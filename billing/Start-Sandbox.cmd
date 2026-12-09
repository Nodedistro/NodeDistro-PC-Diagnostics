@echo off
setlocal
cd /d "%~dp0"
echo NodeDistro PC Diagnostics - local sandbox only
if not exist ".venv\Scripts\python.exe" (
    py -3 -m venv .venv
    if errorlevel 1 goto failed
)
".venv\Scripts\python.exe" -m pip install -r requirements.txt
if errorlevel 1 goto failed
".venv\Scripts\python.exe" start_sandbox.py
if errorlevel 1 goto failed
exit /b 0
:failed
echo Sandbox startup failed. Review local configuration.
exit /b 1
