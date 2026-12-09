using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Management;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;
using System.Web.Script.Serialization;

[assembly: AssemblyTitle("NodeDistro PC Diagnostics")]
[assembly: AssemblyCompany("NodeDistro")]
[assembly: AssemblyProduct("NodeDistro PC Diagnostics")]
[assembly: AssemblyVersion("0.8.3.0")]
[assembly: AssemblyFileVersion("0.8.3.0")]

internal static class Program {
    [STAThread] static int Main(string[] args) {
        if(args.Length==1 && args[0]=="--self-test") {
            return NDImageEngine.Crc32(Encoding.ASCII.GetBytes("123456789"),9)==3421780262u &&
              Assembly.GetExecutingAssembly().GetManifestResourceNames().Contains("GpuBenchmark.html") &&
              Assembly.GetExecutingAssembly().GetManifestResourceNames().Contains("Editions.json") ? 0 : 2;
        }
        if(args.Length!=0)return 1;
        Application.EnableVisualStyles();Application.SetCompatibleTextRenderingDefault(false);
        try {Application.Run(new MainWindow());return 0;}
        catch(Exception ex){MessageBox.Show(ex.Message,"NodeDistro startup error",MessageBoxButtons.OK,MessageBoxIcon.Error);return 1;}
    }
}
internal sealed class MainWindow : Form {
    const string Storage=@"root\Microsoft\Windows\Storage";
    const string Cim=@"root\cimv2";
    const string Release="https://github.com/Nodedistro/NodeDistro-PC-Diagnostics/releases";
    const string Website="https://nodedistro.github.io/NodeDistro-PC-Diagnostics/";
    readonly Label heading=new Label(),status=new Label();
    readonly FlowLayoutPanel nav=new FlowLayoutPanel(),tools=new FlowLayoutPanel();
    readonly RichTextBox output=new RichTextBox();
    readonly DataGridView disks=new DataGridView();
    readonly Panel body=new Panel();
    readonly Timer monitor=new Timer(),update=new Timer();
    int view=0; bool busy=false;
    string updateText="Not checked yet.";
    readonly Dictionary<string,double> peaks=new Dictionary<string,double>();
    public MainWindow(){
        Text="NodeDistro PC Diagnostics | 0.8.3 Preview";StartPosition=FormStartPosition.CenterScreen;Size=new Size(1160,780);MinimumSize=new Size(930,590);Font=new Font("Segoe UI",10);
        nav.Dock=DockStyle.Left;nav.Width=238;nav.FlowDirection=FlowDirection.TopDown;nav.WrapContents=false;nav.AutoScroll=true;nav.Padding=new Padding(12);nav.BackColor=Color.FromArgb(21,33,54);
        nav.Controls.Add(new Label{Text="NODEDISTRO\r\nPC DIAGNOSTICS",ForeColor=Color.White,Font=new Font("Segoe UI",17,FontStyle.Bold),Width=205,Height=78});
        var main=new Panel{Dock=DockStyle.Fill,Padding=new Padding(18),BackColor=Color.FromArgb(240,244,249)};
        heading.Dock=DockStyle.Top;heading.Height=48;heading.Font=new Font("Segoe UI",21,FontStyle.Bold);
        tools.Dock=DockStyle.Top;tools.Height=88;tools.AutoScroll=true;
        status.Dock=DockStyle.Bottom;status.Height=38;status.Text="Ready | Native C# preview";
        body.Dock=DockStyle.Fill;output.Dock=DockStyle.Fill;output.ReadOnly=true;output.WordWrap=false;output.Font=new Font("Consolas",10);output.BackColor=Color.White;output.DetectUrls=false;
        disks.Dock=DockStyle.Fill;disks.ReadOnly=true;disks.AllowUserToAddRows=false;disks.AllowUserToDeleteRows=false;disks.MultiSelect=false;disks.SelectionMode=DataGridViewSelectionMode.FullRowSelect;disks.AutoSizeColumnsMode=DataGridViewAutoSizeColumnsMode.Fill;disks.RowHeadersVisible=false;disks.BackgroundColor=Color.White;
        body.Controls.Add(output);body.Controls.Add(disks);main.Controls.Add(body);main.Controls.Add(status);main.Controls.Add(tools);main.Controls.Add(heading);Controls.Add(main);Controls.Add(nav);
        Nav("Overview",()=>Report("PC overview",Inventory));
        Nav("Partition manager",ShowDisks);
        Nav("Storage health",()=>Report("Storage health",StorageReport));
        Nav("Performance",()=>Report("Performance",Performance));
        Nav("Network",()=>Report("Network diagnostics",NetworkReport));
        Nav("Devices and drivers",()=>Report("Device diagnostics",Devices));
        Nav("Event logs",()=>Report("Recent Windows errors",Events));
        Nav("Security",()=>Report("Security status",Security));
        Nav("Repair center",Repair);
        Nav("Benchmarks",Benchmarks);
        Nav("Live temperatures",Temperatures);
        Nav("Native image tools",Images);
        Nav("Recovery workspace",Recovery);
        Nav("USB media creator",Usb);
        Nav("Application updates",Updates);
        Nav("Free / Premium / Business",Editions);
        Nav("Full diagnostic report",()=>Report("Full diagnostic report",()=>Inventory()+StorageReport()+Performance()+NetworkReport()+Devices()+Security()+Events()));
        monitor.Interval=5000;monitor.Tick+=(s,e)=>RefreshTemps();
        update.Interval=1500;update.Tick+=(s,e)=>{update.Stop();CheckUpdates(false);};
        Shown+=(s,e)=>{Report("PC overview",Inventory);update.Start();};
        FormClosing+=(s,e)=>{if(busy){e.Cancel=true;status.Text="An operation is running; close after it completes.";return;}monitor.Stop();update.Stop();};
    }
    void Nav(string text,Action action){
        var b=new Button{Text=text,Width=203,Height=37,FlatStyle=FlatStyle.Flat,BackColor=Color.FromArgb(38,58,84),ForeColor=Color.White,TextAlign=ContentAlignment.MiddleLeft};
        b.FlatAppearance.BorderSize=0;b.Click+=(s,e)=>{if(!busy)Safe(action);};nav.Controls.Add(b);
    }
    void Button(string text,Action action){var b=new Button{Text=text,AutoSize=true,Height=34};b.Click+=(s,e)=>{if(!busy)Safe(action);};tools.Controls.Add(b);}
    void Safe(Action a){try{a();}catch(Exception ex){status.Text="Operation blocked or failed";MessageBox.Show(this,ex.Message,"NodeDistro",MessageBoxButtons.OK,MessageBoxIcon.Warning);}}
    bool Confirm(string msg){return MessageBox.Show(this,msg,"NodeDistro confirmation",MessageBoxButtons.YesNo,MessageBoxIcon.Warning,MessageBoxDefaultButton.Button2)==DialogResult.Yes;}
    void Page(string name,string text,bool grid=false){
        view++;monitor.Stop();while(tools.Controls.Count>0)tools.Controls[0].Dispose();heading.Text=name;output.Text=text;output.Visible=!grid;disks.Visible=grid;status.Text="Ready | Preview";
    }
    void ExportButtons(){Button("Save report",()=>SaveText(output.Text));Button("Copy",()=>{if(output.TextLength>0)Clipboard.SetText(output.Text);});}
    void SaveText(string text){using(var d=new SaveFileDialog{Filter="Text report (*.txt)|*.txt",FileName="NodeDistro-Diagnostics.txt"}){if(d.ShowDialog(this)==DialogResult.OK){File.WriteAllText(d.FileName,text,Encoding.UTF8);status.Text="Saved locally.";}}}
    async void Work(Func<string> job,int expected){
        if(busy)return;busy=true;nav.Enabled=false;tools.Enabled=false;UseWaitCursor=true;status.Text="Working...";
        try{string result=await Task.Run(job);if(!IsDisposed&&view==expected){output.Text=result;status.Text="Complete. Review results.";}}
        catch(Exception ex){if(!IsDisposed){output.Text="Operation failed: "+ex.Message;status.Text="Failed";}}
        finally{busy=false;if(!IsDisposed){nav.Enabled=true;tools.Enabled=true;UseWaitCursor=false;}}
    }
    void Report(string name,Func<string> fn){Page(name,"Collecting information...");ExportButtons();Work(fn,view);}
    static List<ManagementObject> Query(string ns,string wql){
        var rows=new List<ManagementObject>();
        using(var search=new ManagementObjectSearcher(new ManagementScope(@"\\.\"+ns),new ObjectQuery(wql),new EnumerationOptions{Timeout=TimeSpan.FromSeconds(8),ReturnImmediately=true,Rewindable=false}))
        using(var results=search.Get())foreach(ManagementObject o in results)rows.Add(o);
        return rows;
    }
    static object Val(ManagementBaseObject o,string p){try{return o[p];}catch(ManagementException){return null;}}
    static string Str(ManagementBaseObject o,string p){object v=Val(o,p);if(v==null)return "";var arr=v as Array;return arr==null?Convert.ToString(v):String.Join(", ",arr.Cast<object>().Select(x=>Convert.ToString(x)).ToArray());}
    static bool Flag(ManagementBaseObject o,string p){object v=Val(o,p);if(!(v is bool))throw new InvalidOperationException("Cannot verify "+p);return (bool)v;}
    static ulong Num(ManagementBaseObject o,string p){object v=Val(o,p);if(v==null)throw new InvalidOperationException("Missing "+p);return Convert.ToUInt64(v);}
    static string Block(string title,string ns,string cls,string[] fields,string where=""){
        var s=new StringBuilder().AppendLine("\r\n=== "+title+" ===");try{
            var rows=Query(ns,"SELECT * FROM "+cls+where);if(rows.Count==0)s.AppendLine("No matching records.");
            foreach(var row in rows){foreach(string field in fields)s.AppendLine(field+": "+Str(row,field));s.AppendLine();row.Dispose();}
        }catch(Exception ex){s.AppendLine("Unavailable: "+ex.Message);}return s.ToString();
    }
    static string Inventory(){return Block("Windows",Cim,"Win32_OperatingSystem",new[]{"Caption","Version","BuildNumber","OSArchitecture","LastBootUpTime"})+Block("CPU",Cim,"Win32_Processor",new[]{"Name","NumberOfCores","NumberOfLogicalProcessors","MaxClockSpeed"})+Block("RAM",Cim,"Win32_PhysicalMemory",new[]{"DeviceLocator","Capacity","Speed","ConfiguredClockSpeed"})+Block("Graphics",Cim,"Win32_VideoController",new[]{"Name","DriverVersion","CurrentHorizontalResolution","CurrentVerticalResolution"})+Block("Motherboard",Cim,"Win32_BaseBoard",new[]{"Manufacturer","Product"})+Block("BIOS",Cim,"Win32_BIOS",new[]{"Manufacturer","SMBIOSBIOSVersion"});}
    static string StorageReport(){return Block("Disks",Storage,"MSFT_Disk",new[]{"Number","FriendlyName","BusType","PartitionStyle","Size","HealthStatus","OperationalStatus"})+Block("Volumes",Storage,"MSFT_Volume",new[]{"DriveLetter","FileSystem","FileSystemLabel","Size","SizeRemaining","HealthStatus"})+Block("Reliability counters",Storage,"MSFT_StorageReliabilityCounter",new[]{"DeviceId","Temperature","Wear","PowerOnHours","ReadErrorsTotal","WriteErrorsTotal"})+"\r\nMissing counters are unavailable, not proof of health.";}
    static string Performance(){return Block("Memory",Cim,"Win32_OperatingSystem",new[]{"TotalVisibleMemorySize","FreePhysicalMemory"})+Block("CPU snapshot",Cim,"Win32_Processor",new[]{"Name","LoadPercentage"});}
    static string NetworkReport(){return Block("Network adapters",Cim,"Win32_NetworkAdapter",new[]{"Name","NetConnectionStatus","Speed"}," WHERE PhysicalAdapter = TRUE");}
    static string Devices(){return Block("Device problems",Cim,"Win32_PnPEntity",new[]{"Name","Status","ConfigManagerErrorCode"}," WHERE ConfigManagerErrorCode <> 0")+Block("Graphics drivers",Cim,"Win32_VideoController",new[]{"Name","DriverVersion"})+Block("Battery",Cim,"Win32_Battery",new[]{"Name","BatteryStatus","EstimatedChargeRemaining"});}
    static string Security(){return Block("Defender", @"root\Microsoft\Windows\Defender","MSFT_MpComputerStatus",new[]{"AntivirusEnabled","RealTimeProtectionEnabled","AntivirusSignatureLastUpdated"})+Block("Firewall",@"root\StandardCimv2","MSFT_NetFirewallProfile",new[]{"Name","Enabled"})+Block("TPM",@"root\CIMV2\Security\MicrosoftTpm","Win32_Tpm",new[]{"IsEnabled_InitialValue","IsActivated_InitialValue","SpecVersion"})+SecureBoot();}
    static string SecureBoot(){try{var value=Microsoft.Win32.Registry.GetValue(@"HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\SecureBoot\State","UEFISecureBootEnabled",null);return "\r\nSecure Boot registry status: "+(value==null?"Unavailable":Convert.ToInt32(value)==1?"Enabled":"Disabled");}catch{return "\r\nSecure Boot status unavailable.";}}
    static string Events(){var s=new StringBuilder();foreach(string name in new[]{"System","Application"}){s.AppendLine("\r\n=== "+name+" ===");try{using(var log=new EventLog(name)){int count=0;for(int i=log.Entries.Count-1;i>=0&&count<40;i--){var e=log.Entries[i];if(e.TimeGenerated<DateTime.Now.AddDays(-7))break;if(e.EntryType==EventLogEntryType.Error){s.AppendLine(e.TimeGenerated+" | "+e.Source+" | "+e.InstanceId);count++;}}}}catch(Exception ex){s.AppendLine("Unavailable: "+ex.Message);}}return s.ToString();}
    static string Sys(string name){return Path.Combine(Environment.SystemDirectory,name);}
    static void RunNative(string name,string args=""){Process.Start(new ProcessStartInfo(Sys(name),args){UseShellExecute=true});}
    static void Open(string target){Process.Start(new ProcessStartInfo("explorer.exe","\""+target+"\""){FileName=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"),UseShellExecute=true});}
    void DiskManagement(){RunNative("mmc.exe","\""+Sys("diskmgmt.msc")+"\"");}
    void ShowDisks(){
        Page("Partition manager","",true);disks.Rows.Clear();disks.Columns.Clear();
        foreach(string h in new[]{"Disk","Partition","Letter","Size GiB","Offset bytes","Type","System","Windows"})disks.Columns.Add(h,h);
        foreach(var p in Query(Storage,"SELECT * FROM MSFT_Partition")){
            disks.Rows.Add(Str(p,"DiskNumber"),Str(p,"PartitionNumber"),Str(p,"DriveLetter"),(Num(p,"Size")/1073741824.0).ToString("F2"),Str(p,"Offset"),Str(p,"GptType")!=""?Str(p,"GptType"):Str(p,"MbrType"),Str(p,"IsSystem"),Str(p,"IsBoot"));p.Dispose();
        }
        Button("Refresh",ShowDisks);Button("Create / resize / delete / format",DiskManagement);Button("Disk inventory",()=>Report("Disk inventory",StorageReport));Button("Scan C:",()=>RunNative("chkdsk.exe","C: /scan"));Button("Repair C: on reboot",()=>RepairC());
        status.Text="Read-only partition inventory. Layout changes open native Windows Disk Management; direct editing is not yet ported.";
    }
    void RepairC(){if(!String.Equals(Environment.GetEnvironmentVariable("SystemDrive"),"C:",StringComparison.OrdinalIgnoreCase))throw new InvalidOperationException("C: is not the Windows system drive.");if(Confirm("Back up files first. Open Windows CHKDSK repair and confirm scheduling if prompted? No automatic restart."))RunNative("chkdsk.exe","C: /f");}
    void Repair(){
        Page("Repair center","Native Windows repair utilities. Each runs separately and requires confirmation for changes.\r\nNo automatic restart, repair or security changes.");
        Button("SFC verify",()=>RunNative("sfc.exe","/verifyonly"));
        Button("SFC repair",()=>{if(Confirm("Back up files. Run Windows system file repair?"))RunNative("sfc.exe","/scannow");});
        Button("DISM scan",()=>RunNative("dism.exe","/Online /Cleanup-Image /ScanHealth"));
        Button("DISM repair",()=>{if(Confirm("Back up files. Repair the Windows component store?"))RunNative("dism.exe","/Online /Cleanup-Image /RestoreHealth");});
        Button("C: scan",()=>RunNative("chkdsk.exe","C: /scan"));Button("C: reboot repair",RepairC);
        Button("Memory diagnostic",()=>{if(Confirm("Save work. Open Windows Memory Diagnostic?"))RunNative("MdSched.exe");});
    }
    static string HashBenchmark(){byte[] b=new byte[4*1024*1024];using(var rng=RandomNumberGenerator.Create())rng.GetBytes(b);using(var sha=SHA256.Create()){sha.ComputeHash(b);var sw=Stopwatch.StartNew();int n=0;while(n<64&&sw.Elapsed.TotalSeconds<3){sha.ComputeHash(b);n++;}return String.Format("Single-thread SHA-256\r\n{0:F1} MiB/s\r\n{1} MiB processed\r\nNot a universal CPU score.",4*n/Math.Max(sw.Elapsed.TotalSeconds,0.000001),4*n);}}
    void Benchmarks(){Page("Benchmark center","Short CPU hashing, legacy WinSAT and bounded WebGL 2 browser graphics test.\r\nNot a gaming FPS score. Avoid running on a machine with cooling problems.");Button("CPU quick test",()=>Report("CPU benchmark",HashBenchmark));Button("CPU WinSAT",()=>{if(Confirm("Run a short native CPU assessment?"))RunNative("winsat.exe","cpu -encryption");});Button("Graphics WinSAT",()=>{if(Confirm("Run the legacy desktop graphics assessment?"))RunNative("winsat.exe","dwm");});Button("WebGL 2",OpenBenchmark);}
    void OpenBenchmark(){Open(Website+"gpu-benchmark.html");}
    void Temperatures(){Page("Live temperatures","Collecting sensor readings...");peaks.Clear();Button("Refresh",RefreshTemps);Button("Stop",()=>{monitor.Stop();status.Text="Monitoring stopped.";});monitor.Start();RefreshTemps();}
    async void RefreshTemps(){if(busy||heading.Text!="Live temperatures")return;int current=view;try{var data=await Task.Run(()=>ReadTemps());if(IsDisposed||view!=current)return;var s=new StringBuilder("Readings every 5 seconds. Missing values are unavailable.\r\n\r\n");foreach(var kv in data){double peak;if(!peaks.TryGetValue(kv.Key,out peak)||kv.Value>peak)peaks[kv.Key]=kv.Value;s.AppendLine(String.Format("{0}: {1:F1} C (peak {2:F1} C)",kv.Key,kv.Value,peaks[kv.Key]));}if(data.Count==0)s.AppendLine("No supported sensors.");output.Text=s.ToString();}catch(Exception ex){if(!IsDisposed&&view==current)status.Text=ex.Message;}}
    static Dictionary<string,double> ReadTemps(){var a=new Dictionary<string,double>();try{foreach(var r in Query(Storage,"SELECT * FROM MSFT_StorageReliabilityCounter")){object t=Val(r,"Temperature");if(t!=null){double c=Convert.ToDouble(t);if(c>0&&c<150)a["Storage "+Str(r,"DeviceId")]=c;}r.Dispose();}}catch{}try{foreach(var r in Query(@"root\LibreHardwareMonitor","SELECT * FROM Sensor WHERE SensorType='Temperature'")){object t=Val(r,"Value");if(t!=null){double c=Convert.ToDouble(t);if(c>0&&c<150)a["Hardware "+Str(r,"Identifier")+" "+Str(r,"Name")]=c;}r.Dispose();}}catch{}return a;}
    void Images(){Page("Native image tools","Verified raw image cloning, GPT CRC inspection and recovery into a NEW image.\r\nMaximum 64 GiB, GPT tools require 512-byte sectors. No physical disk writes or deleted-entry carving.");Button("Clone image",()=>ImageAction(1));Button("Inspect GPT",()=>ImageAction(0));Button("Repair GPT copy",()=>ImageAction(2));}
    void ImageAction(int mode){string src,dst=null;using(var d=new OpenFileDialog{Filter="Raw images (*.img;*.raw;*.dd)|*.img;*.raw;*.dd",CheckFileExists=true}){if(d.ShowDialog(this)!=DialogResult.OK)return;src=d.FileName;}if(mode!=0){using(var d=new SaveFileDialog{Filter="Raw image (*.img)|*.img",DefaultExt="img",AddExtension=true}){if(d.ShowDialog(this)!=DialogResult.OK)return;dst=d.FileName;}if(!Confirm("Create a new image? Source is read-only. Incomplete output must not be used."))return;}Page("Image operation","Working...");ExportButtons();Work(()=>mode==0?NDImageEngine.Inspect(src):mode==1?NDImageEngine.Clone(src,dst):NDImageEngine.Recover(src,dst),view);}
    void Recovery(){Page("Recovery workspace","Offline recovery tools are independent projects. Native live-disk cloning, relocation and carving are not implemented.\r\nThe Windows Recovery Drive wizard can erase selected USB media. Back up first.");Button("Image tools",Images);Button("Clone / image",()=>Open("https://rescuezilla.com/download"));Button("Move partitions",()=>Open("https://gparted.org/livecd.php"));Button("Recover partitions",()=>Open("https://www.cgsecurity.org/wiki/TestDisk"));Button("Recovery USB",()=>{if(Confirm("Open Windows Recovery Drive? Back up the chosen USB before using the wizard."))RunNative("RecoveryDrive.exe");});}
    void Usb(){Page("USB media creator","Windows UEFI media: mount a trusted Windows ISO in File Explorer, then select the mounted DVD and an empty removable FAT32 USB flash drive.\r\nNo formatting, overwrite, or raw disk writes. Large WIM splitting is pending in this native migration.\r\nLinux and other ISO formats require a separate writer. NodeDistro cannot enforce external writer target selection.");Button("Create Windows USB",CreateUsb);Button("Eligible USB drives",()=>Report("Eligible USB drives",()=>String.Join("\r\n",UsbMedia.Targets().Select(x=>x.Root+" | "+x.Name).DefaultIfEmpty("None detected").ToArray())));Button("Linux ISO writer",()=>Open("https://rufus.ie/"));}
    void CreateUsb(){
        var sources=DriveInfo.GetDrives().Where(x=>x.DriveType==DriveType.CDRom&&x.IsReady).Select(x=>x.RootDirectory.FullName).ToArray();
        var targets=UsbMedia.Targets();if(sources.Length==0||targets.Count==0)throw new InvalidOperationException("Mount a Windows ISO and connect an empty eligible FAT32 flash drive.");
        using(var d=new Form{Text="Windows UEFI USB",Size=new Size(620,250),StartPosition=FormStartPosition.CenterParent,FormBorderStyle=FormBorderStyle.FixedDialog}){
            var source=new ComboBox{Left=20,Top=40,Width=560,DropDownStyle=ComboBoxStyle.DropDownList};source.Items.AddRange(sources);
            var target=new ComboBox{Left=20,Top=105,Width=560,DropDownStyle=ComboBoxStyle.DropDownList};target.Items.AddRange(targets.Select(x=>x.Root+" | "+x.Name).ToArray());
            d.Controls.Add(new Label{Text="Mounted DVD / ISO",Left=20,Top=15,AutoSize=true});d.Controls.Add(source);d.Controls.Add(new Label{Text="Removable FAT32 USB only",Left=20,Top=80,AutoSize=true});d.Controls.Add(target);
            var ok=new Button{Text="Continue",Left=465,Top=155,Width=115,DialogResult=DialogResult.OK};d.Controls.Add(ok);d.AcceptButton=ok;
            if(d.ShowDialog(this)!=DialogResult.OK||source.SelectedIndex<0||target.SelectedIndex<0)return;
            string src=sources[source.SelectedIndex];var dst=targets[target.SelectedIndex];
            if(!Confirm("Copy Windows media to "+dst.Root+" ("+dst.Name+")? Existing files are not overwritten. Do not disconnect the flash drive."))return;
            Page("USB media creation","Copying and verifying files...");Work(()=>UsbMedia.CopyWindows(src,dst),view);
        }
    }
    void Updates(){Page("Application updates","Installed 0.8.3\r\n"+updateText+"\r\nUnsigned packages require manual review and installation.");Button("Check now",()=>CheckUpdates(true));Button("Official releases",()=>Open(Release));}
    async void CheckUpdates(bool explicitCheck){
        try{string result=await Task.Run(()=>{var req=(HttpWebRequest)WebRequest.Create(Website+"version.json");req.Timeout=5000;req.ReadWriteTimeout=5000;req.AllowAutoRedirect=false;using(var res=req.GetResponse())using(var reader=new StreamReader(res.GetResponseStream())){char[] b=new char[4097];int n=reader.ReadBlock(b,0,b.Length);if(n>4096)throw new InvalidDataException();var data=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(new string(b,0,n));Version v;if(!Version.TryParse(Convert.ToString(data["version"]),out v))throw new InvalidDataException();return v>new Version(0,8,3)?"New preview available: "+v:"Published version: "+v;}});updateText=result;}catch{updateText="Update check unavailable. Review official releases manually.";}
        if(IsDisposed)return;if(heading.Text=="Application updates")output.Text="Installed 0.8.3\r\n"+updateText+"\r\nNo unattended installation of unsigned previews.";else if(updateText.StartsWith("New preview")&&!busy)status.Text=updateText;
    }
    void Editions(){Page("NodeDistro editions",Resource("Editions.json")+"\r\nSandbox catalog configured. All preview tools remain unlocked. Public purchases are disabled. Local test license activation is available with the sandbox server.");Button("Compare editions",()=>Open(Website+"#editions"));Button("Buy with test checkout",()=>Open("http://127.0.0.1:8765/"));Button("Test license activation",TestLicense);Button("Inventory CSV",ExportInventory);}
    void TestLicense(){
        Page("Test license activation","Sandbox only. Start the local billing service, complete a test checkout, then copy the NDPC-TEST key from the order page.\r\nAll preview features remain unlocked. No production license is granted.");
        Button("Buy with test checkout",()=>Open("http://127.0.0.1:8765/"));
        Button("Activate / verify / deactivate",()=> {
            using(var d=new Form{Text="NodeDistro test license",Size=new Size(720,275),StartPosition=FormStartPosition.CenterParent,FormBorderStyle=FormBorderStyle.FixedDialog,MaximizeBox=false,MinimizeBox=false}){
                var key=new TextBox{Left=20,Top=48,Width=660,UseSystemPasswordChar=true,MaxLength=74};
                var label=new Label{Left=20,Top=16,Width=660,Height=28,Text="Paste the NDPC-TEST license from your local test checkout"};
                var result=new Label{Left=20,Top=128,Width=660,Height=90,Text="No verification performed."};
                d.Controls.Add(label);d.Controls.Add(key);d.Controls.Add(result);
                foreach(string action in new[]{"activate","verify","deactivate"}){
                    string chosen=action;
                    var b=new Button{Text=action,Left=20+120*d.Controls.OfType<Button>().Count(),Top=88,Width=110,Height=32};
                    b.Click+=async (sender,args)=>{
                        string value=key.Text.Trim().ToUpperInvariant();
                        if(!System.Text.RegularExpressions.Regex.IsMatch(value,@"^NDPC-TEST-[0-9A-F]{64}$")){result.Text="Enter a valid sandbox key.";return;}
                        foreach(var control in d.Controls.OfType<Button>())control.Enabled=false;
                        result.Text="Checking local sandbox server...";
                        try{
                            string reply=await Task.Run(()=>RequestTestLicense(chosen,value));
                            if(!d.IsDisposed)result.Text=reply;
                        }catch(Exception){if(!d.IsDisposed)result.Text="Test service unavailable or response could not be verified. Start billing/server.py locally.";}
                        finally{if(!d.IsDisposed)foreach(var control in d.Controls.OfType<Button>())control.Enabled=true;}
                    };
                    d.Controls.Add(b);
                }
                d.ShowDialog(this);
            }
        });
    }
    static string RequestTestLicense(string action,string key){
        string machine;
        using(var baseKey=Microsoft.Win32.RegistryKey.OpenBaseKey(Microsoft.Win32.RegistryHive.LocalMachine,Microsoft.Win32.RegistryView.Registry64))
        using(var reg=baseKey.OpenSubKey(@"SOFTWARE\Microsoft\Cryptography")){
            machine=reg==null?null:reg.GetValue("MachineGuid") as string;
        }
        if(String.IsNullOrWhiteSpace(machine))throw new InvalidOperationException("Windows installation ID unavailable.");
        string id;
        using(var sha=SHA256.Create())id=BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes("NodeDistro-PC-Diagnostics-sandbox-v1:"+machine))).Replace("-","").ToLowerInvariant();
        var serializer=new JavaScriptSerializer();
        byte[] data=Encoding.UTF8.GetBytes(serializer.Serialize(new{key=key,device=id}));
        var req=(HttpWebRequest)WebRequest.Create("http://127.0.0.1:8765/api/test-license/"+action);
        req.Proxy=null;req.Method="POST";req.ContentType="application/json";req.ContentLength=data.Length;req.AllowAutoRedirect=false;req.Timeout=20000;req.ReadWriteTimeout=20000;
        using(var stream=req.GetRequestStream())stream.Write(data,0,data.Length);
        WebResponse response;
        try{response=req.GetResponse();}catch(WebException ex){if(ex.Response==null)throw;response=ex.Response;}
        using(response)using(var reader=new StreamReader(response.GetResponseStream())){
            char[] buffer=new char[4097];int n=reader.ReadBlock(buffer,0,buffer.Length);if(n>4096)throw new InvalidDataException();
            var obj=serializer.Deserialize<Dictionary<string,object>>(new string(buffer,0,n));
            if(!obj.ContainsKey("message"))throw new InvalidDataException();
            if(obj.ContainsKey("ok")&&obj["ok"] is bool&&(bool)obj["ok"]&&obj.ContainsKey("environment")&&Convert.ToString(obj["environment"])=="sandbox"){
                return Convert.ToString(obj["message"])+"\r\n"+Convert.ToString(obj["edition"])+" | "+Convert.ToString(obj["term"])+" | Devices "+Convert.ToString(obj["devices"])+"/"+Convert.ToString(obj["limit"])+"\r\nSandbox verification only.";
            }
            return "Not verified: "+Convert.ToString(obj["message"]);
        }
    }
    static string Resource(string name){using(var s=Assembly.GetExecutingAssembly().GetManifestResourceStream(name))using(var r=new StreamReader(s))return r.ReadToEnd();}
    void ExportInventory(){using(var d=new SaveFileDialog{Filter="CSV (*.csv)|*.csv",FileName="NodeDistro-Inventory.csv"}){if(d.ShowDialog(this)!=DialogResult.OK)return;var s=new StringBuilder("Category,Item,Value\r\n");foreach(var row in Query(Cim,"SELECT Name,NumberOfLogicalProcessors FROM Win32_Processor")){s.AppendLine("CPU,Model,"+Csv(Str(row,"Name")));s.AppendLine("CPU,Logical processors,"+Csv(Str(row,"NumberOfLogicalProcessors")));row.Dispose();}foreach(var row in Query(Storage,"SELECT FriendlyName,Size,HealthStatus FROM MSFT_Disk")){s.AppendLine("Disk,Model,"+Csv(Str(row,"FriendlyName")));s.AppendLine("Disk,Size bytes,"+Csv(Str(row,"Size")));s.AppendLine("Disk,Health status,"+Csv(Str(row,"HealthStatus")));row.Dispose();}File.WriteAllText(d.FileName,s.ToString(),Encoding.UTF8);status.Text="Local inventory saved.";}}
    static string Csv(string s){if(s.TrimStart().Length>0&&"=+-@".Contains(s.TrimStart()[0]))s="'"+s;return "\""+s.Replace("\"","\"\"")+"\"";}
    internal static List<ManagementObject> Wmi(string ns,string wql){return Query(ns,wql);}
    internal static string Field(ManagementBaseObject o,string name){return Str(o,name);}
    internal static bool Bool(ManagementBaseObject o,string name){return Flag(o,name);}
    internal static ulong UInt(ManagementBaseObject o,string name){return Num(o,name);}
}
