# NodeDistro WinPE recovery ISO builder (preview)

Requires an authorized Windows build machine with Microsoft Windows ADK Deployment Tools and matching Windows PE add-on installed. Use the elevated Deployment and Imaging Tools Environment. Microsoft binaries are not included in this repository.

Run Build-Recovery.cmd with two new absolute local paths: a nonexistent WinPE working directory and a nonexistent output ISO path. The builder creates an amd64 WinPE image with a NodeDistro command menu and native Windows recovery utilities. It does not write to USB devices, distribute Microsoft binaries, change boot configuration or run disk repair automatically. Validate the ISO by booting an isolated VM before using it on real hardware. Use Windows Recovery Drive for a supported recovery USB. The recovery image does not contain the desktop GUI or a native partition-moving engine.
