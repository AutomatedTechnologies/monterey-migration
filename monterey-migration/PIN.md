# PIN — runtime-fetched artifacts (never redistributed)

Package version 0.2.6 (2026-12-25, installer-media remedy:
media partition carved on the external 1 TB disk, no removable
device; pins unchanged). Pins below
are unchanged from 0.1.0/0.2.0; phases S, C, and D fetch nothing.
Pinned 2026-12-19 from researcher-verified primary sources. The
phase scripts enforce every pin at runtime on the rig. A mismatch
is a STOP; no alternative artifact is searched for, ever.

## OpenCore-Patcher.pkg 2.5.1

- URL: https://github.com/dortania/OpenCore-Legacy-Patcher/releases/download/2.5.1/OpenCore-Patcher.pkg
- Size: 738,123,145 bytes
- SHA-256: e4b65f633f97818b26135ba19e528e59dd100a986cf11bdcde62ef51f1e1603a
  (matches the GitHub release asset digest)
- Release date: 2026-09-19, current stable at pin time
- Signer, third-party reported: Developer ID Installer: Mykola
  Grymalyuk (S74BDJXQMD), notarized. Because this is reported
  rather than rig-verified, phases A, B, and E gate on
  `pkgutil --check-signature` (signer) and
  `spctl --assess --type install -v` (accepted, Notarized
  Developer ID) at runtime and STOP on any mismatch.
  Catalina pkgutil prints no notarization line; rig-verified
  2026-12-24 (0.2.5 remedy).
- What the package installs (OCLP 2.5.1 source,
  ci_tooling/build_modules/package.py): the app at
  `Library/Application Support/Dortania/OpenCore-Patcher.app`
  under the install target, the SUID privileged helper at
  `Library/PrivilegedHelperTools/com.dortania.opencore-legacy-patcher.privileged-helper`,
  and an Applications alias created by the postinstall script.
  Phase B installs it with `installer -target /Volumes/external1TB`
  for staging; phase E installs it with `installer -target /` on
  Monterey so the helper exists where root patching requires it.
- Command-line use only (OCLP 2.5.1 source at tag 2.5.1):
  `support/utilities.py` defines `--build`, `--model`,
  `--disable_sip`, `--disable_smb`, and `--patch_sys_vol`.
  `support/arguments.py` `_build_handler` runs model defaults,
  then overrides sip_status/secure_status to True unless
  `--disable_sip`/`--disable_smb` are passed;
  `efi_builder/security.py` writes csr-active-config bytes
  03080000 and SecureBootModel Disabled only when those are
  False. Phase B therefore always passes both flags and gates
  the built config.plist on both values before any EFI copy.
  `sys_patch/sys_patch.py` `start_patch` returns exit 0 on
  internal failure, so phase E requires positive output
  evidence before recording patched, and `_patch_root_vol`
  also installs OCLP's auto-patcher LaunchAgent (disclosed
  side effect). `constants.py` places build output at
  `<cwd>/Build-Folder/OpenCore-Build`; `support/install.py`
  defines the EFI transfer (mount, remove/copy EFI/OC, System,
  boot.efi; EFI/BOOT only when boot_efi is set) that phase B
  replicates with fingerprinting, bounded move-aside instead
  of deletion, boot-path gating, and hash read-back. The
  `--disk` argument exists in 2.5.1 but is unused by the build
  handler, so no phase relies on it. No OCLP GUI step exists
  in this package. Analytics opt-out is best-effort, not
  proven. Whether the distribution pkg accepts the non-boot
  staging target is rig-unproven; gates fail closed.
- License: mixed — BSD-4 repository with GPL and Apple binaries
  bundled. Fetched at runtime only; never mirrored in this
  package.

## InstallAssistant.pkg — macOS Monterey 12.7.6 (build 21H1320)

- URL: https://swcdn.apple.com/content/downloads/24/16/062-40406-A_LQ4WW26M04/j7bl9ygay5prezturwh72ai10fvseh2uhw/InstallAssistant.pkg
- Size: 12,409,187,001 bytes
- SHA-1: c6c739887291bb4ac38f62e98a783ea078c7a529
- Payload host: swcdn.apple.com (Apple CDN). Metadata trust:
  AppleDB, via the OCLP 2.5.1 acquisition route. The URL above is
  the pin; if Apple retires it, the package STOPs rather than
  hunting for a substitute.
- Identity checks at runtime: pkgutil signature names an Apple
  signer; the pinned package is always installed over any
  pre-existing app (a pre-existing app never skips the pin), with
  `installer -target /Volumes/external1TB` so the app lands under
  external1TB/Applications and never on the internal Catalina
  container with its about 12.7 GB not allocated; the installed
  app is exactly "Install macOS Monterey.app" with bundle version
  17.7.61 (Apple versions the installer app itself in the 17.x
  series; 17.7.61 is the app for Monterey 12.7.6 build 21H1320),
  and any other or unreadable version STOPs phase B before media
  creation; createinstallmedia is present and executable; the app
  verifies against the Apple codesign anchor.
  OpenCore-Patcher.app is gated the same way: pinned package
  always installed over any pre-existing app, app version exactly
  2.5.1 or STOP.
- Apple property, fetched at runtime only; never mirrored here.
- No fallback route: if the pinned fetch fails on the rig, the
  package STOPs and reports. There is no GUI download fallback
  in this package.

## Target facts behind the pins

- Monterey 12.7.6, build 21H1320, released 2024-07-29, final
  Monterey release, no security updates since (permanent flag).
  Apple: https://support.apple.com/en-ca/109033 and
  https://support.apple.com/en-gb/120910
- MacBookAir5,2 is OCLP-supported; HD 4000 root patches are
  required on Monterey, with SIP lowered permanently
  (csr-active-config bytes 03080000, via `--disable_sip`),
  AMFI handling stage-dependent (amfi=0x80 or AMFIPass), and
  SecureBootModel Disabled (via `--disable_smb`).
  https://dortania.github.io/OpenCore-Legacy-Patcher/MONTEREY-DROP.html
  https://dortania.github.io/OpenCore-Legacy-Patcher/POST-INSTALL.html
