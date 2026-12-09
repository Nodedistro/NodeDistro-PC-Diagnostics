# NodeDistro PC Diagnostics — native C# preview 0.8.3

Windows x64 WinForms application compiled directly to an EXE; no PowerShell launcher, runtime scripts or build scripts. Uses Windows WMI/Storage APIs and native Windows utilities. Build with Python 3, .NET Framework compiler and .NET SDK 8 on Windows: python build/build.py. CI uses cmd and Python for compilation and MSI installation checks. Recovery ISO builder uses ADK batch tools.

## Included
Hardware, storage, device, network, event, security and performance diagnostics; local reports; Windows repair tools including CHKDSK; bounded CPU benchmark and WebGL 2 page; optional sensor monitoring; verified raw image cloning and GPT image repair copy; Windows Recovery Drive; Free/Premium/Business catalog and CSV inventory; release notifications. All preview tools unlocked.

## Native migration limitations
Partition inventory is read-only inside the app; create, resize, format and delete open Windows Disk Management. Direct partition editing and whole disk erase are not ported yet. USB creator accepts mounted Windows x64 UEFI optical media and an empty, already formatted, removable FAT32 USB flash drive; no overwrites, formatting or raw writes. Oversized WIM splitting is not yet ported. Linux ISO support remains an external Rufus handoff. Physical disk cloning, partition moving and recovery of deleted entries absent from both GPT copies remain unimplemented. No unsigned unattended update installation. ADK recovery builder needs local ADK and WinPE add-on. No production certification or paid licensing.

## Downloads
[Releases](https://github.com/Nodedistro/NodeDistro-PC-Diagnostics/releases) • [Website](https://nodedistro.github.io/NodeDistro-PC-Diagnostics/). Private repo access required. New versions publish automatically after passing packaging checks. Do not use disk-changing tools on irreplaceable data; test in an isolated VM with disposable media. See testing/RELEASE-CHECKLIST.md.

## Approved pricing
Free CAD $0. Premium CAD $4.99/month, $39.99/year, $99.99 lifetime (1 PC planned). Business CAD $19.99/month, $179.99/year, $399.99 lifetime (5 PCs planned). Before applicable taxes. All preview features remain unlocked; checkout, payment collection and activation are not enabled. The catalog is not a billing service or proof of license entitlement. See billing/README.md for implementation requirements.

## Sandbox payment development
Stripe test products and six prices are configured. A local-only test Checkout and billing portal harness is in billing/. Public checkout, production license activation and real tax collection remain disabled. See billing/README.md for prerequisites and limitations.

Local sandbox license keys and activation are implemented in billing/server.py. Use the desktop edition screen to open local Checkout or activate/verify/deactivate a test license. Preview features are not gated. See billing/README.md.

Neon sandbox persistence is supported using the server-only NDPC_SANDBOX_DATABASE_URL environment variable. Database schema `ndpc_sandbox` has been provisioned in the PC Diagnostics project. Local SQLite remains available for development; no automatic migration of local orders or production billing is enabled.

For authorized sandbox operators on Windows, `billing/Start-Sandbox.cmd` starts guided test setup with private credential prompts and a dedicated Neon role. See billing/README.md.

Sandbox regression tests cover mocked Checkout, subscription changes, refund/dispute checks, ownership isolation and concurrent activation limits. No real purchases are used.

Guided sandbox startup now requires an existing verified Neon Auth account and a local access code, with upstream session checks and account-scoped test orders. This is local development only; real endpoint and checkout testing remain pending.

A restricted hosted sandbox package is available under billing/deploy/ (Gunicorn, Docker Compose and Caddy TLS). Deployment requires an authorized hosting target, private secrets and verified testing. No public or live billing is enabled.
