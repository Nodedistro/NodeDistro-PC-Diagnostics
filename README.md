# NodeDistro PC Diagnostics — native C# preview 0.8.0

Windows x64 WinForms application compiled directly to an EXE; no PowerShell launcher, runtime scripts or build scripts. Uses Windows WMI/Storage APIs and native Windows utilities. Build with Python 3, .NET Framework compiler and .NET SDK 8 on Windows: python build/build.py. CI uses cmd and Python for compilation and MSI installation checks. Recovery ISO builder uses ADK batch tools.

## Included
Hardware, storage, device, network, event, security and performance diagnostics; local reports; Windows repair tools including CHKDSK; bounded CPU benchmark and WebGL 2 page; optional sensor monitoring; verified raw image cloning and GPT image repair copy; Windows Recovery Drive; Free/Premium/Business catalog and CSV inventory; release notifications. All preview tools unlocked.

## Native migration limitations
Partition inventory is read-only inside the app; create, resize, format and delete open Windows Disk Management. Direct partition editing and whole disk erase are not ported yet. USB creator accepts mounted Windows x64 UEFI optical media and an empty, already formatted, removable FAT32 USB flash drive; no overwrites, formatting or raw writes. Oversized WIM splitting is not yet ported. Linux ISO support remains an external Rufus handoff. Physical disk cloning, partition moving and recovery of deleted entries absent from both GPT copies remain unimplemented. No unsigned unattended update installation. ADK recovery builder needs local ADK and WinPE add-on. No production certification or paid licensing.

## Downloads
[Releases](https://github.com/Nodedistro/NodeDistro-PC-Diagnostics/releases) • [Website](https://nodedistro.github.io/NodeDistro-PC-Diagnostics/). Private repo access required. New versions publish automatically after passing packaging checks. Do not use disk-changing tools on irreplaceable data; test in an isolated VM with disposable media. See testing/RELEASE-CHECKLIST.md.
