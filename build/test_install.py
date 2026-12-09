"""Installer smoke test on an isolated Windows CI runner."""
import pathlib, os, subprocess
root=pathlib.Path(__file__).resolve().parents[1]
msi=root/"dist/NodeDistro-PC-Diagnostics-x64.msi"
exe=pathlib.Path(os.environ["ProgramFiles"])/"NodeDistro/PC Diagnostics/NodeDistro-PC-Diagnostics-x64.exe"
log=pathlib.Path(os.environ["RUNNER_TEMP"])/"nodedistro-msi.log"
if exe.exists(): raise RuntimeError("Existing installation; use isolated CI runner")
try:
    subprocess.run(["msiexec.exe","/i",str(msi),"/qn","/norestart","/l*v",str(log)],check=True)
    if not exe.is_file(): raise RuntimeError("Installed EXE missing")
    subprocess.run([str(exe),"--self-test"],check=True)
finally:
    if exe.exists(): subprocess.run(["msiexec.exe","/x",str(msi),"/qn","/norestart"],check=True)
if exe.exists(): raise RuntimeError("Uninstall left EXE behind")
