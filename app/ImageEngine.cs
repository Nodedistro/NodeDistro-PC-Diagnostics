using System;
using System.IO;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Text;

public static class NDImageEngine {
    const int S=512;
    const long MaxBytes=64L*1024*1024*1024;
    static void Need(bool ok,string why){if(!ok)throw new InvalidDataException(why);}
    static string ImagePath(string path,bool exists){
        Need(!String.IsNullOrWhiteSpace(path) && System.Text.RegularExpressions.Regex.IsMatch(path,@"^[A-Za-z]:\\[^:]+$"),"Only normal local drive paths are supported.");
        string full=Path.GetFullPath(path);
        string ext=Path.GetExtension(full).ToLowerInvariant();
        Need(ext==".img"||ext==".raw"||ext==".dd","Only raw image files are supported.");
        var drive=new DriveInfo(Path.GetPathRoot(full));
        Need(drive.DriveType==DriveType.Fixed,"Use an ordinary file on a local fixed drive.");
        for(DirectoryInfo dir=new DirectoryInfo(Path.GetDirectoryName(full));dir!=null;dir=dir.Parent)
            Need(dir.Exists && (dir.Attributes&FileAttributes.ReparsePoint)==0,"Linked or missing directories are unsupported.");
        if(exists){
            var f=new FileInfo(full);
            Need(f.Exists&&(f.Attributes&FileAttributes.ReparsePoint)==0,"Choose a regular image file.");
            Need(f.Length>0&&f.Length<=MaxBytes,"Preview supports images up to 64 GiB.");
        }else Need(!File.Exists(full)&&!Directory.Exists(full),"Destination must be a new file.");
        return full;
    }
    static byte[] Read(FileStream f,long offset,int count){
        Need(offset>=0&&count>=0&&offset<=f.Length-count,"Read outside image.");
        f.Position=offset;var b=new byte[count];int p=0;
        while(p<count){int n=f.Read(b,p,count-p);Need(n>0,"Unexpected end of image.");p+=n;}return b;
    }
    static void Write(FileStream f,long offset,byte[] b){Need(offset>=0&&offset<=f.Length-b.Length,"Write outside output.");f.Position=offset;f.Write(b,0,b.Length);}
    static uint U32(byte[] b,int p){return BitConverter.ToUInt32(b,p);}
    static ulong U64(byte[] b,int p){return BitConverter.ToUInt64(b,p);}
    static void Put(byte[] b,int p,byte[] v){Buffer.BlockCopy(v,0,b,p,v.Length);}
    public static uint Crc32(byte[] b,int count){
        uint c=0xffffffffu;for(int i=0;i<count;i++){c^=b[i];for(int k=0;k<8;k++)c=(c&1)!=0?(c>>1)^0xedb88320u:c>>1;}return ~c;
    }
    static bool Equal(byte[] a,byte[] b){if(a.Length!=b.Length)return false;for(int i=0;i<a.Length;i++)if(a[i]!=b[i])return false;return true;}
    static bool Empty(byte[] a,int pos,int length){for(int i=0;i<length;i++)if(a[pos+i]!=0)return false;return true;}
    static string Hash(Stream s){s.Position=0;using(var h=SHA256.Create()){return BitConverter.ToString(h.ComputeHash(s)).Replace("-","").ToLowerInvariant();}}
    sealed class Header{
        public byte[] Raw,Entries; public ulong Current,Other,First,Last,Array; public uint Count,EntrySize,HeaderSize;
    }
    static Header Parse(FileStream f,ulong lba){
        Need(f.Length%S==0&&f.Length>=68*S,"Only 512-byte-sector GPT images are supported.");
        ulong end=(ulong)(f.Length/S-1);
        byte[] b=Read(f,checked((long)lba*S),S);
        Need(Encoding.ASCII.GetString(b,0,8)=="EFI PART","GPT signature missing.");
        Need(U32(b,8)==0x10000,"Unsupported GPT revision.");
        uint size=U32(b,12);Need(size>=92&&size<=S,"Invalid GPT header size.");
        uint crc=U32(b,16);var tmp=(byte[])b.Clone();Array.Clear(tmp,16,4);
        Need(Crc32(tmp,(int)size)==crc,"GPT header CRC mismatch.");
        var h=new Header{Raw=b,HeaderSize=size,Current=U64(b,24),Other=U64(b,32),First=U64(b,40),Last=U64(b,48),Array=U64(b,72),Count=U32(b,80),EntrySize=U32(b,84)};
        Need(h.Current==lba&&h.Other==(lba==1?end:1)&&h.First>=34&&h.First<=h.Last&&h.Last<end,"Invalid GPT bounds.");
        Need(h.Count>=1&&h.Count<=4096&&h.EntrySize==128,"Unsupported GPT entry geometry.");
        int bytes=checked((int)(h.Count*h.EntrySize));ulong sectors=(ulong)((bytes+S-1)/S);
        Need(lba==1 ? (h.Array==2&&h.Array+sectors<=h.First):(h.Array==end-sectors&&h.Array>h.Last),"Nonstandard GPT metadata layout.");
        h.Entries=Read(f,checked((long)h.Array*S),bytes);
        Need(Crc32(h.Entries,bytes)==U32(b,88),"GPT entry array CRC mismatch.");
        var ranges=new List<Tuple<ulong,ulong>>();
        var ids=new HashSet<Guid>();
        for(int i=0;i<h.Count;i++){
            int p=i*128;if(Empty(h.Entries,p,16))continue;
            ulong a=U64(h.Entries,p+32),z=U64(h.Entries,p+40);
            Need(a>=h.First&&a<=z&&z<=h.Last,"Partition outside usable range.");
            foreach(var r in ranges)Need(z<r.Item1||a>r.Item2,"Overlapping GPT entries.");
            ranges.Add(Tuple.Create(a,z));byte[] id=new byte[16];Buffer.BlockCopy(h.Entries,p+16,id,0,16);
            var g=new Guid(id);Need(g!=Guid.Empty&&ids.Add(g),"Duplicate or empty partition identifier.");
        }
        return h;
    }
    static Header TryParse(FileStream f,ulong lba,out string error){try{error=null;return Parse(f,lba);}catch(InvalidDataException e){error=e.Message;return null;}}
    static void CheckMbr(FileStream f){
        byte[] m=Read(f,0,S);Need(m[510]==0x55&&m[511]==0xaa,"Protective MBR missing.");
        int count=0;for(int i=0;i<4;i++){int p=446+16*i;if(m[p+4]!=0){Need(m[p+4]==0xee&&U32(m,p+8)==1,"Hybrid MBR unsupported.");count++;}}
        Need(count==1,"Protective MBR must have one entry.");
    }
    static bool Agree(Header a,Header b){return a.First==b.First&&a.Last==b.Last&&a.Count==b.Count&&a.EntrySize==b.EntrySize&&Equal(a.Entries,b.Entries)&&Equal(Slice(a.Raw,56,16),Slice(b.Raw,56,16));}
    static byte[] Slice(byte[] a,int p,int n){var b=new byte[n];Buffer.BlockCopy(a,p,b,0,n);return b;}
    static string Describe(Header h){var s=new StringBuilder();if(h==null)return "No valid GPT copy.";s.AppendLine("CRC-validated header and partition entry array.");for(int i=0;i<h.Count;i++){int p=i*128;if(Empty(h.Entries,p,16))continue;s.AppendFormat("Partition {0}: LBA {1} to {2}; {3}\r\n",i+1,U64(h.Entries,p+32),U64(h.Entries,p+40),Encoding.Unicode.GetString(h.Entries,p+56,72).TrimEnd('\0'));}return s.ToString();}
    public static string Inspect(string source){
        source=ImagePath(source,true);using(var f=new FileStream(source,FileMode.Open,FileAccess.Read,FileShare.Read)){
            CheckMbr(f);string e1,e2;var a=TryParse(f,1,out e1);var b=TryParse(f,(ulong)(f.Length/S-1),out e2);
            return "Primary GPT: "+(a==null?e1:"valid")+"\r\nBackup GPT: "+(b==null?e2:"valid")+"\r\n"+(a!=null&&b!=null?(Agree(a,b)?"Copies agree.\r\n":"Copies disagree; automatic recovery blocked.\r\n"):"") + Describe(a??b);
        }
    }
    static string Copy(string source,string dest,Action<FileStream,FileStream> transform){
        source=ImagePath(source,true);dest=ImagePath(dest,false);
        Need(!String.Equals(source,dest,StringComparison.OrdinalIgnoreCase),"Source and destination must differ.");
        bool created=false;
        try{
            using(var src=new FileStream(source,FileMode.Open,FileAccess.Read,FileShare.Read)){
                Need(src.Length<=MaxBytes&&src.Length>0,"Unsupported image size.");
                var drive=new DriveInfo(Path.GetPathRoot(dest));Need(drive.AvailableFreeSpace>=src.Length+16*1024*1024,"Insufficient destination free space.");
                using(var dst=new FileStream(dest,FileMode.CreateNew,FileAccess.ReadWrite,FileShare.None,1024*1024)){
                    created=true;src.CopyTo(dst,1024*1024);dst.Flush(true);
                    string hash=Hash(src);Need(hash==Hash(dst),"Clone verification failed.");
                    if(transform!=null){transform(src,dst);dst.Flush(true);}
                    return "Original SHA-256: "+hash+"\r\nOutput SHA-256: "+Hash(dst)+"\r\nOutput: "+dest+"\r\nOriginal image was opened read-only.";
                }
            }
        }catch{if(created){/* Preserve incomplete output for inspection; never delete arbitrary paths. */}throw;}
    }
    public static string Clone(string source,string dest){return Copy(source,dest,null);}
    static void WriteHeader(FileStream f,Header h,ulong lba,ulong other,ulong array){
        byte[] b=(byte[])h.Raw.Clone();Put(b,24,BitConverter.GetBytes(lba));Put(b,32,BitConverter.GetBytes(other));Put(b,72,BitConverter.GetBytes(array));Array.Clear(b,16,4);Put(b,88,BitConverter.GetBytes(Crc32(h.Entries,h.Entries.Length)));Put(b,16,BitConverter.GetBytes(Crc32(b,(int)h.HeaderSize)));
        Write(f,checked((long)array*S),h.Entries);Write(f,checked((long)lba*S),b);
    }
    public static string Recover(string source,string dest){
        return Copy(source,dest,delegate(FileStream src,FileStream dst){
            CheckMbr(src);ulong end=(ulong)(src.Length/S-1);string e1,e2;var a=TryParse(src,1,out e1);var b=TryParse(src,end,out e2);
            Need((a==null)!=(b==null),"Exactly one CRC-valid GPT copy is required. Conflicting or fully deleted entries cannot be reconstructed.");
            var h=a??b;ulong sectors=(ulong)((h.Entries.Length+S-1)/S);
            Need(h.First>=2+sectors&&h.Last<end-sectors,"No room for standard GPT metadata.");
            WriteHeader(dst,h,1,end,2);WriteHeader(dst,h,end,1,end-sectors);
            Need(Agree(Parse(dst,1),Parse(dst,end)),"Restored GPT verification failed.");
        })+"\r\nGPT metadata restored from the surviving copy. This does not recover entries deleted from both tables or verify file-system contents.";
    }
}
