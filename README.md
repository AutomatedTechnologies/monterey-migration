# macOS Monterey Migration — MacBookAir5,2 (0.1.0, testing)

Detroit Automation Academy tooling for one machine: the MacBook Air
(13-inch, Mid 2012), model MacBookAir5,2, 4 GB RAM, Intel HD Graphics
4000, currently running macOS Catalina 10.15.7 on an external APFS
volume. Catalina is the newest macOS Apple supports on this model.
This package installs macOS Monterey 12.7.6 (build 21H1320) to a new
APFS volume named Monterey in the same external container, booted
through OpenCore Legacy Patcher (OCLP) 2.5.1. The internal High
Sierra disk, the Ubuntu partition, external1TB data, and the Catalina
volume are never touched. Status: testing. Nothing in this package
has been rig-run; the verdict is the owner's read-back.

## Permanent flags — read before ARM

- **Unsupported by Apple.** Monterey does not support MacBookAir5,2.
  This is a patched install. Apple support will not help with it.
- **SIP lowered permanently on the Monterey volume.** The HD 4000
  graphics root patches require lowered System Integrity Protection
  (csr-active-config 0x803, SecureBootModel Disabled, set by OCLP).
  That is a permanent security reduction on that volume, not a
  temporary install step.
- **Root patches are wiped by macOS updates.** Every Monterey update
  removes the graphics patches; the machine may boot unaccelerated
  or not at all until root patches are reapplied from
  OpenCore-Patcher.app. Reapply after every update, every time.
- **No delta updates.** Updates on a patched install are full
  downloads of about 12 GB, not small deltas.
- **Monterey security is frozen.** 12.7.6 (2024-07-29) is the final
  Monterey release. No security updates have shipped since and none
  are expected. Every month, Monterey is one month staler.
- **4 GB RAM performance.** Monterey on 4 GB is slow and swap-heavy.
  Expect single-application work, long launches, and beachballs
  under memory pressure. The external USB hard disk adds its own
  slowness; the drive must stay connected to boot Monterey.
- **Unsigned Academy tooling.** First open is right-click, then Open.
  The scripts are readable in the bundle; read them before ARM.

## What is fetched, never redistributed

This package contains no Apple installer and no OCLP binary. Phase A
fetches both at runtime, pinned by size and hash, and verifies
package signatures before any use (see PIN.md):

- OpenCore-Patcher.pkg 2.5.1 from the dortania GitHub release.
  License is mixed (BSD-4 repository, GPL and Apple binaries
  bundled), which is why it is fetched, never mirrored here.
- InstallAssistant.pkg for Monterey 12.7.6 from Apple's CDN
  (swcdn.apple.com), pinned by size and SHA-1.

A pin or signature mismatch is a STOP. The package never searches
for an alternative artifact.

## Phases

- **Phase A — fetch and verify.** Dry run: inventory and gates
  (exact model, Catalina 10.15.x, AC power, RAM report, 60 GB free
  floor on the target container, backup recency). Type ARM to
  download both pinned artifacts into the work dir and verify them.
  No disk or system change.
- **Phase B — installer media and volume.** Dry run first. You name
  the exact USB device (16–256 GB, external, USB protocol); the
  script fingerprints it, resolves the mounted USB volume and
  verifies in the dry run, before ARM, that the volume belongs to
  that fingerprinted device (however the volume was named), and
  re-verifies the fingerprint immediately before createinstallmedia
  erases that device and only that device. It always installs the
  pinned Monterey installer and OpenCore-Patcher packages over any
  pre-existing apps and gates both app versions exactly, then adds
  the Monterey APFS volume. Typed ARM plus a second typed
  confirmation naming the device are both required.
- **Phase C — your hands.** PHASE-C.md, screen by screen: build and
  install OpenCore with the OCLP GUI onto the external disk EFI
  partition recorded by phase B, boot through OpenCore, install
  Monterey to the Monterey volume, apply root patches. Every screen
  has an expected result and a stop condition.
- **Phase D — verify.** Read-only checks on Monterey: OS version and
  build, graphics acceleration, SIP state, Wi-Fi, Bluetooth, audio,
  sleep and wake (manual), JavaDistro presence. PASS, FAIL, WARN,
  and MANUAL lines; non-zero exit on any FAIL.

Logs and state live in ~/Library/Logs/AcademyMontereyMigration.
Downloads live in ~/MontereyMigrationWork (about 13 GB). After a
phase D pass, delete that work dir and the staged installer app to
reclaim about 25 GB of container space; both can be re-fetched by
phase A if ever needed again.

## Gates, all fail-closed

Exact model MacBookAir5,2. Starting OS Catalina 10.15.x for phases
A and B; Monterey 12.7.x for phase D. AC power required. RAM under
8 GB warns and continues — this rig has 4 GB by design. Free-space
floor 60 GB on the target container (install about 26 GB, staged
installer about 12 GB, one future full update about 12 GB, patches,
snapshots, swap). On this rig's 100 GB Catalina container that 60 GB
floor is the most likely first STOP; the remedy is an owner space
ruling, never scripted deletion. Time Machine backup under 7 days old, or a typed
OVERRIDE. Dry run is the default everywhere; typed ARM before any
write. The package never erases a whole disk, never converts a
filesystem, and never writes the internal disk.

## Rollback

1. Reboot holding Option. Pick Catalina-External for Catalina, or
   the High Sierra volume for the internal rig. Monterey and
   OpenCore are bypassed entirely; nothing needs repair.
2. To remove Monterey: boot Catalina, open Disk Utility, select the
   Monterey volume in the external container, and delete that volume
   only (Volume, then Delete APFS Volume). Never erase the disk or
   the container; Catalina-External shares the container.
3. To remove OpenCore: boot Catalina, mount the external disk EFI
   partition recorded in the phase B state file
   (diskutil mount <efi-partition>), and delete the EFI/OC folder
   and EFI/BOOT folder that OCLP installed there. If any other
   folder is present, stop and inspect before deleting anything.
   Unmount with diskutil unmount. Option-boot then offers only the
   Apple volumes again.
4. The USB installer media can be erased in Disk Utility at any
   time; nothing on it is needed after install.

## License

Academy-original tooling under the Academy License (revocable).
Apple and OpenCore Legacy Patcher artifacts are fetched at runtime
under their own licenses and are not part of this package.
