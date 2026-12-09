using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Management;
using System.Security.Cryptography;
internal static class UsbMedia{
    const string Storage=@"root\Microsoft\Windows\Storage",Cim=@"root\cimv2";
    internal sealed class Target{public string Root,Name,DiskId,VolumeId;public ulong Disk,Offset,Size;}
    static void Need(bool x,string msg){if(!x)throw new InvalidOperationException(msg);}
    static Target Inspect(string root){
        Need(root.Length==3&&root[0]>='D'&&root[0]<='Z'&&root.Substring(1)==@":\","Invalid USB root.");
        var drive=new DriveInfo(root);Need(drive.IsReady&&drive.DriveType==DriveType.Removable&&drive.DriveFormat=="FAT32","Requires removable FAT32.");
        var parts=MainWindow.Wmi(Storage,"SELECT * FROM MSFT_Partition").Where(x=>MainWindow.Field(x,"DriveLetter")==root.Substring(0,1)).ToList();
        Need(parts.Count==1,"Partition ambiguous.");var p=parts[0];
        ulong number=MainWindow.UInt(p,"DiskNumber");
        var ds=MainWindow.Wmi(Storage,"SELECT * FROM MSFT_Disk WHERE Number="+number);
        Need(ds.Count==1,"Disk ambiguous.");var d=ds[0];
        Need(MainWindow.UInt(d,"BusType")==7&&!MainWindow.Bool(d,"IsBoot")&&!MainWindow.Bool(d,"IsSystem")&&!MainWindow.Bool(d,"IsOffline")&&!MainWindow.Bool(d,"IsReadOnly")&&!MainWindow.Bool(p,"IsSystem")&&!MainWindow.Bool(p,"IsBoot")&&!MainWindow.Bool(p,"IsReadOnly")&&!MainWindow.Bool(p,"IsHidden"),"USB target is protected.");
        Need(MainWindow.UInt(d,"HealthStatus")==0,"Disk not healthy.");
        var physical=MainWindow.Wmi(Cim,"SELECT * FROM Win32_DiskDrive WHERE Index="+number);
        Need(physical.Count==1&&MainWindow.Field(physical[0],"MediaType").IndexOf("Removable",StringComparison.OrdinalIgnoreCase)>=0,"Fixed USB disk blocked.");
        Need(MainWindow.Wmi(Storage,"SELECT * FROM MSFT_Partition WHERE DiskNumber="+number).Count==1,"Requires one USB partition.");
        var sys=Environment.GetEnvironmentVariable("SystemDrive");Need(!String.IsNullOrEmpty(sys)&&!root.StartsWith(sys,StringComparison.OrdinalIgnoreCase),"System drive blocked.");
        foreach(var x in MainWindow.Wmi(Storage,"SELECT * FROM MSFT_Partition"))if(MainWindow.Field(x,"DriveLetter")==sys.Substring(0,1))Need(MainWindow.UInt(x,"DiskNumber")!=number,"System disk blocked.");
        var volumes=MainWindow.Wmi(Storage,"SELECT * FROM MSFT_Volume").Where(x=>MainWindow.Field(x,"DriveLetter")==root.Substring(0,1)).ToList();
        Need(volumes.Count==1&&MainWindow.UInt(volumes[0],"HealthStatus")==0,"Volume identity or health unavailable.");
        string diskId=MainWindow.Field(d,"UniqueId"),volumeId=MainWindow.Field(volumes[0],"UniqueId");
        Need(!String.IsNullOrWhiteSpace(diskId)&&!String.IsNullOrWhiteSpace(volumeId),"Identity missing.");
        Need(MainWindow.Wmi(Storage,"SELECT * FROM MSFT_Disk").Count(x=>MainWindow.Field(x,"UniqueId")==diskId)==1,"Disk identity ambiguous.");
        return new Target{Root=root,Name=MainWindow.Field(d,"FriendlyName"),Disk=number,DiskId=diskId,VolumeId=volumeId,Offset=MainWindow.UInt(p,"Offset"),Size=MainWindow.UInt(p,"Size")};
    }
    internal static List<Target> Targets(){var r=new List<Target>();foreach(var d in DriveInfo.GetDrives())try{r.Add(Inspect(d.RootDirectory.FullName));}catch{}return r;}
    static void Recheck(Target t){var x=Inspect(t.Root);Need(x.Disk==t.Disk&&x.DiskId==t.DiskId&&x.VolumeId==t.VolumeId&&x.Offset==t.Offset&&x.Size==t.Size,"USB identity changed.");}
    static string Hash(string p){using(var f=File.OpenRead(p))using(var sha=SHA256.Create())return Convert.ToBase64String(sha.ComputeHash(f));}
    static IEnumerable<FileInfo> Files(DirectoryInfo dir){foreach(var f in dir.GetFiles()){Need((f.Attributes&FileAttributes.ReparsePoint)==0,"Linked source file.");yield return f;}foreach(var d in dir.GetDirectories()){Need((d.Attributes&FileAttributes.ReparsePoint)==0,"Linked source folder.");foreach(var f in Files(d))yield return f;}}
    internal static string CopyWindows(string source,Target t){
        var sd=new DriveInfo(source);Need(sd.IsReady&&sd.DriveType==DriveType.CDRom,"Source must be mounted optical media.");
        Need(File.Exists(Path.Combine(source,@"EFI\BOOT\BOOTX64.EFI"))&&File.Exists(Path.Combine(source,@"sources\boot.wim")),"Not supported Windows x64 UEFI media.");
        Recheck(t);Need(!Directory.EnumerateFileSystemEntries(t.Root).Any(p=>!new[]{"System Volume Information","$RECYCLE.BIN"}.Contains(Path.GetFileName(p),StringComparer.OrdinalIgnoreCase)),"USB must be empty.");
        var files=Files(new DirectoryInfo(source)).ToList();Need(files.Count>0&&files.All(f=>f.Length<=4294967295L),"FAT32 file-size limit exceeded; use a compatible writer. WIM splitting is not yet ported.");
        Need(new DriveInfo(t.Root).AvailableFreeSpace>=files.Sum(f=>f.Length)+32*1024*1024,"Insufficient space.");
        foreach(var f in files){
            Recheck(t);string rel=f.FullName.Substring(source.Length);Need(!Path.IsPathRooted(rel)&&!rel.Contains(":")&&!rel.Split('\\').Any(x=>x==".."||x=="."),"Invalid source path.");
            string dst=Path.Combine(t.Root,rel),parent=Path.GetDirectoryName(dst);
            for(var d=new DirectoryInfo(parent);d!=null;d=d.Parent)if(d.Exists)Need((d.Attributes&FileAttributes.ReparsePoint)==0,"Linked target directory.");
            Directory.CreateDirectory(parent);
            using(var input=new FileStream(f.FullName,FileMode.Open,FileAccess.Read,FileShare.Read))using(var output=new FileStream(dst,FileMode.CreateNew,FileAccess.Write,FileShare.None)){input.CopyTo(output);output.Flush(true);}
            Recheck(t);Need(Hash(f.FullName)==Hash(dst),"Hash mismatch. Partial media is not bootable verified media.");
        }
        return "Copied and SHA-256 verified "+files.Count+" files. No disk was formatted or existing files overwritten. Boot compatibility is not yet validated.";
    }
}
