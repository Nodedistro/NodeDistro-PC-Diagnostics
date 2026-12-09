# Release validation checklist

Status: packaging checks automated; functional validation pending. This checklist is not a completed test report.

## Automated checks
- Windows PowerShell script syntax.
- x64 EXE resource self-test.
- MSI installation, installed EXE resource self-test, and uninstallation on a hosted runner.
- SHA-256 checksums before publishing a preview.

## Manual validation in an isolated Windows VM
Use a clean VM snapshot and disposable virtual disks with synthetic files, not a personal PC. Keep the real host disks disconnected from the guest.

- Launch portable EXE and installed MSI; confirm UAC cancellation and startup errors are handled.
- Inspect diagnostic pages and export a report locally; confirm no unexpected upload or repair.
- Compare disk inventory and reported sizes with Windows Disk Management.
- Verify cancel/discard leaves the layout unchanged. Verify stale selection and protected-system operations are rejected.
- On a disposable test disk only, verify creation, supported resize, formatting, deletion and whole-disk erase against expected layouts. Verify synthetic files on non-target volumes remain intact.
- Validate CHKDSK scan and repair scheduling on a dedicated test VM; confirm no automatic reboot.
- Validate no claims of healthy hardware are made when reliability counters are unavailable.
- Verify upgrade and uninstall behavior with existing application data.
- Test Windows 10 and Windows 11 x64, including encrypted-volume restrictions and different display scaling.
- Document failures, versions, evidence and reviewer sign-off. Resolve any data-loss or incorrect-target issue before distribution.

## Production release gates
- Functional tests above pass with recorded evidence and an independent review.
- Trusted Authenticode signing for the EXE and MSI, verified on Windows; signing credentials are kept outside the repository.
- Review distribution terms, privacy statements and support channel; do not change private repository visibility without authorization.
- Keep unsigned builds clearly labeled as preview. Disk recovery, cloning, partition moving and bootable recovery require separate engineering and testing.
