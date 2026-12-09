using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Windows.Forms;

[assembly: AssemblyTitle("NodeDistro PC Diagnostics")]
[assembly: AssemblyProduct("NodeDistro PC Diagnostics")]
[assembly: AssemblyCompany("NodeDistro")]
[assembly: AssemblyDescription("Windows diagnostics and partition management preview")]
[assembly: AssemblyVersion("0.7.0.0")]
[assembly: AssemblyFileVersion("0.7.0.0")]
internal static class Launcher
{
    private static readonly string[] Scripts = {
        "Start-PartitionManager.ps1", "Diagnostics.ps1",
        "PartitionManager.ps1", "PartitionCreation.ps1", "AdvancedTools.ps1", "NativeTools.ps1", "ImageEngine.cs", "GpuBenchmark.html", "UsbMedia.ps1", "Editions.ps1", "Editions.json"
    };
    [STAThread]
    private static int Main(string[] args)
    {
        // CI can check the embedded resources without touching storage.
        if (args.Length == 1 && args[0] == "--self-test") {
            foreach (string name in Scripts) {
                using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(name)) {
                    if (stream == null || stream.Length == 0) return 2;
                }
            }
            return 0;
        }
        string directory = null;
        try {
            if (args.Length != 0) throw new InvalidOperationException("Unsupported arguments.");
            if (!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator))
                throw new InvalidOperationException("Administrator permission is required.");
            // Program Files is protected from non-administrator writes. Do not execute
            // elevated scripts extracted to a user-writable temp or download directory.
            string programFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            if (String.IsNullOrWhiteSpace(programFiles)) throw new InvalidOperationException("Program Files unavailable.");
            directory = Path.Combine(programFiles, "NodeDistro-PCD-Session-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(directory);
            foreach (string name in Scripts) {
                using (Stream source = Assembly.GetExecutingAssembly().GetManifestResourceStream(name)) {
                    if (source == null) throw new InvalidOperationException("Missing embedded resource: " + name);
                    using (FileStream dest = new FileStream(Path.Combine(directory, name), FileMode.CreateNew, FileAccess.Write, FileShare.None))
                        source.CopyTo(dest);
                }
            }
            string system = Environment.GetFolderPath(Environment.SpecialFolder.System);
            string powershell = Path.Combine(system, @"WindowsPowerShell\v1.0\powershell.exe");
            var start = new ProcessStartInfo(powershell,
                "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \"" + Path.Combine(directory, Scripts[0]) + "\"");
            start.WorkingDirectory = directory;
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            using (Process child = Process.Start(start)) {
                if (child == null) throw new InvalidOperationException("Cannot start Windows PowerShell.");
                child.WaitForExit();
                return child.ExitCode;
            }
        } catch (Exception ex) {
            MessageBox.Show(ex.Message, "NodeDistro PC Diagnostics", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        } finally {
            if (directory != null) {
                try { Directory.Delete(directory, true); } catch { /* no broad cleanup */ }
            }
        }
    }
}
