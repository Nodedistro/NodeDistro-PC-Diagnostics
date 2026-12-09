# NodeDistro PC Diagnostics

A Windows 10/11 x64 preview maintenance suite with a WinForms diagnostics dashboard and Windows-native partition management.

## Download and build
- Each push to main and pull request builds the portable EXE and MSI with GitHub Actions. Open Actions, select a successful run, download the Windows x64 artifact and extract it.
- Successful main builds automatically publish a versioned GitHub prerelease if that installer version has not been released. Existing release assets are never replaced. Tagged builds must match the MSI, EXE assembly, and manifest version. Increment all three version declarations before publishing a new version. The private repository and release assets require authorized GitHub access.
- [Preview releases](https://github.com/Nodedistro/NodeDistro-PC-Diagnostics/releases) contain the EXE, MSI and SHA256SUMS.txt; the workflow verifies the hashes before publishing.
- The portable EXE includes the PowerShell application and requests administrator access. The MSI installs it per machine with a Start menu shortcut. Neither automatically performs a repair or changes a disk.
- For a local build use Windows PowerShell 5.1 and .NET 8 SDK: run build/Build.ps1 from an elevated Windows terminal. The WiX CLI is installed in a local build folder.
- Source launch remains available via app/Launch.cmd.

## Website
The complete static product site is in docs/. Preview locally or deploy on your chosen static host. The Deploy product website workflow deploys automatically after changes to docs/ or the Pages workflow. [Website](https://nodedistro.github.io/NodeDistro-PC-Diagnostics/). The repo stays private; do not assume private release assets are publicly downloadable.

## Capabilities
Hardware, storage reliability counters (when supported), CPU/memory snapshots, network adapters, driver/device errors, Windows events, Defender/firewall/TPM/Secure Boot, local reports, SFC/DISM and memory diagnostic.
Partition map, supported NTFS resize, create/initialize eligible secondary disks, format/delete eligible data partitions, erase eligible non-system physical disks, and CHKDSK C: scan and repair scheduling via native tools.
 
## Safety and limitations
Unsigned preview. Always back up important files and use a disposable Windows VM and virtual disk before testing disk changes. Supported operations use the Windows Storage module, with identity checks, confirmations, and protection for Windows system/boot disks and recovery dependencies. Disk erase is not secure sanitization. A RAW disk may contain recoverable data. Never initialize it unless known empty. C: repair is file-system repair, not physical drive recovery. No partition moving, cloning, bootable recovery environment, secure wipe, or automatic updates. Some controllers cannot provide reliability data. Diagnostics may temporarily block the UI.

CI tests PowerShell syntax, embedded resources and MSI installation/uninstallation, not actual disk mutations, GUI behavior, or hardware-specific functionality. Do not treat successful packaging as production safety certification. Build outputs are unsigned. Code signing and a full Windows VM/VHD functional test are outstanding.

See [the release validation checklist](testing/RELEASE-CHECKLIST.md) before considering any build production-ready.

## Advanced tools (0.5 preview)
Automatic HTTPS version checks notify about new published previews; unsigned packages are installed manually. Bounded CPU hashing and Windows-native CPU/desktop graphics assessments are available, not modern gaming benchmarks. Live temperatures use Windows storage and ACPI sources plus an optional running LibreHardwareMonitor WMI provider; unavailable readings are not inferred. The recovery workspace inspects raw GPT image signatures read-only and opens official Rescuezilla, GParted and TestDisk resources; the Windows Recovery Drive wizard creates recovery USB media. Native physical disk cloning, partition relocation, deleted partition restoration, a custom bootable ISO and silent updating remain unimplemented. The external projects are not bundled or automatically installed.

## Native image and graphics preview (0.6)
The native image workspace clones ordinary local raw image files (up to 64 GiB) into new files with SHA-256 verification. It validates 512-byte-sector GPT headers, entry CRCs and bounds, and can reconstruct one invalid GPT copy from the other valid copy into a separate output image. It does not carve deleted entries or write to real disks. WebGL 2 shader benchmarking uses a local browser page with optional GPU timer support. It is not a gaming FPS score. See recovery/README.md for the local WinPE ISO builder. Physical disk cloning, native partition relocation, recovery of entries absent from both GPT copies and unattended updates remain pending. Signed distribution requires a trusted signing certificate.

## Editions and USB media (0.7 preview)
Free, Premium and Business are proposed feature tiers; the current preview remains unlocked. No checkout, paid activation, or commercial-use license is issued. Local inventory CSV export is available in the edition center. The native Windows x64 UEFI USB builder requires an empty, already formatted FAT32 removable USB flash drive with uniquely identified disk and volume. It copies and verifies files without formatting or raw writes and splits oversized Windows install.wim files when supported. Linux hybrid ISO support is a Rufus website handoff, not a native flasher. NodeDistro cannot constrain external writers. Bootability and physical USB runtime testing remain outstanding. See the website for edition comparisons.
