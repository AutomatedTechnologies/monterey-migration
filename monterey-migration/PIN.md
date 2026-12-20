# PIN — runtime-fetched artifacts (never redistributed)

Package version 0.2.0 (2026-12-20, space phase). Pins below are
unchanged from 0.1.0; phase S fetches nothing. Pinned 2026-12-19
from researcher-verified primary sources. The phase
scripts enforce every pin at runtime on the rig. A mismatch is a
STOP; no alternative artifact is searched for, ever.

## OpenCore-Patcher.pkg 2.5.1

- URL: https://github.com/dortania/OpenCore-Legacy-Patcher/releases/download/2.5.1/OpenCore-Patcher.pkg
- Size: 738,123,145 bytes
- SHA-256: e4b65f633f97818b26135ba19e528e59dd100a986cf11bdcde62ef51f1e1603a
  (matches the GitHub release asset digest)
- Release date: 2026-09-19, current stable at pin time
- Signer, third-party reported: Developer ID Installer: Mykola
  Grymalyuk (S74BDJXQMD), notarized. Because this is reported rather
  than rig-verified, phase A and phase B gate on
  `pkgutil --check-signature` at runtime and STOP if the signer or
  notarization does not match.
- License: mixed — BSD-4 repository with GPL and Apple binaries
  bundled. Fetched at runtime only; never mirrored in this package.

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
  pre-existing app (a pre-existing app never skips the pin), to the
  staging target for the route (installer -target
  /Volumes/external1TB on the space route, so the app lands under
  external1TB/Applications and never on the Catalina container
  with its 12 GB free; installer -target / on the legacy route);
  the installed app is exactly "Install macOS Monterey.app" with bundle
  version 17.7.61 (Apple versions the installer app itself in the
  17.x series; 17.7.61 is the app for Monterey 12.7.6 build
  21H1320), and any other or unreadable version STOPs phase B
  before media creation; createinstallmedia is present and
  executable; the app verifies against the Apple codesign anchor.
  OpenCore-Patcher.app is gated the same way: pinned package always
  installed over any pre-existing app, app version exactly 2.5.1
  or STOP.
- Apple property, fetched at runtime only; never mirrored here.
- Documented fallback if the pinned fetch fails on the rig: the
  OCLP GUI installer download (Create macOS Installer in
  OpenCore-Patcher.app), which fetches the same InstallAssistant
  from Apple CDN via AppleDB. Using the fallback is the owner's
  ruling, recorded in the state file by hand; the scripts do not
  switch routes on their own.

## Target facts behind the pins

- Monterey 12.7.6, build 21H1320, released 2024-07-29, final
  Monterey release, no security updates since (permanent flag).
  Apple: https://support.apple.com/en-ca/109033 and
  https://support.apple.com/en-gb/120910
- MacBookAir5,2 is OCLP-supported; HD 4000 root patches are required
  on Monterey, with SIP lowered permanently (csr-active-config
  0x803), AMFI handling stage-dependent (amfi=0x80 or AMFIPass), and
  SecureBootModel Disabled.
  https://dortania.github.io/OpenCore-Legacy-Patcher/MONTEREY-DROP.html
  https://dortania.github.io/OpenCore-Legacy-Patcher/POST-INSTALL.html
