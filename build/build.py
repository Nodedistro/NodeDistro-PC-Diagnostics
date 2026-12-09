"""Windows native C# build; no PowerShell subprocesses."""
import hashlib, os, pathlib, subprocess, sys
root = pathlib.Path(__file__).resolve().parents[1]
os.chdir(root)
def run(*args):
    subprocess.run([str(a) for a in args], check=True, cwd=root)
dist = root / "dist"
dist.mkdir(exist_ok=True)
exe = dist / "NodeDistro-PC-Diagnostics-x64.exe"
msi = dist / "NodeDistro-PC-Diagnostics-x64.msi"
csc = pathlib.Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
run(csc, "/nologo", "/target:winexe", "/platform:x64", "/optimize+",
    "/reference:System.Windows.Forms.dll", "/reference:System.Drawing.dll",
    "/reference:System.Management.dll", "/reference:System.Web.Extensions.dll",
    "/out:"+str(exe), "/win32manifest:"+str(root/"installer/app.manifest"),
    "/resource:"+str(root/"app/Editions.json")+",Editions.json",
    "/resource:"+str(root/"app/GpuBenchmark.html")+",GpuBenchmark.html",
    root/"app/Program.cs", root/"app/UsbMedia.cs", root/"app/ImageEngine.cs")
run(exe, "--self-test")
tools = root / ".build-tools"
wix = tools / "wix.exe"
env = os.environ
env["DOTNET_ROLL_FORWARD"] = "Major"
if not wix.exists():
    run("dotnet", "tool", "install", "--tool-path", tools, "wix", "--version", "4.0.5")
run(wix, "build", root/"installer/Package.wxs", "-arch", "x64", "-d", "ExePath="+str(exe), "-o", msi)
with (dist/"SHA256SUMS.txt").open("w", encoding="ascii", newline="\n") as out:
    for path in (exe,msi):
        out.write(hashlib.sha256(path.read_bytes()).hexdigest()+"  "+path.name+"\n")
print("Native packages built.")
