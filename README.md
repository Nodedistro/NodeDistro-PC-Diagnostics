# NodeDistro PC Diagnostics

A Windows 10/11 x64 preview maintenance suite with a WinForms diagnostics dashboard and Windows-native partition management.

## Download and build
- Each push to main and pull request builds the portable EXE and MSI with GitHub Actions. Open Actions, select a successful run, download the Windows x64 artifact and extract it.
- Push a version tag (v0.4.1, for example) to publish a GitHub prerelease after the packaging checks pass. The private repository and release assets require authorized GitHub access.
- The portable EXE includes the PowerShell application and requests administrator access. The MSI installs it per machine with a Start menu shortcut. Neither automatically performs a repair or changes a disk.
- For a local build use Windows PowerShell 5.1 and .NET 8 SDK: run build/Build.ps1 from an elevated Windows terminal. The WiX CLI is installed in a local build folder.
- Source launch remains available via app/Launch.cmd.

## Website
The complete static product site is in docs/. Preview locally or deploy on your chosen static host. The manual Deploy product website workflow targets GitHub Pages after the repository owner enables Pages with GitHub Actions as the source. The repo stays private; do not assume private release assets are publicly downloadable.

## Capabilities
Hardware, storage reliability counters (when supported), CPU/memory snapshots, network adapters, driver/device errors, Windows events, Defender/firewall/TPM/Secure Boot, local reports, SFC/DISM and memory diagnostic.
Partition map, supported NTFS resize, create/initialize eligible secondary disks, format/delete eligible data partitions, erase eligible non-system physical disks, and CHKDSK C: scan and repair scheduling via native tools.
 
## Safety and limitations
Unsigned preview. Always back up important files and use a disposable Windows VM and virtual disk before testing disk changes. Supported operations use the Windows Storage module, with identity checks, confirmations, and protection for Windows system/boot disks and recovery dependencies. Disk erase is not secure sanitization. A RAW disk may contain recoverable data. Never initialize it unless known empty. C: repair is file-system repair, not physical drive recovery. No partition moving, cloning, bootable recovery environment, secure wipe, or automatic updates. Some controllers cannot provide reliability data. Diagnostics may temporarily block the UI.

CI tests PowerShell syntax, embedded resources and MSI installation/uninstallation, not actual disk mutations, GUI behavior, or hardware-specific functionality. Do not treat successful packaging as production safety certification. Build outputs are unsigned. Code signing and a full Windows VM/VHD functional test are outstanding.
