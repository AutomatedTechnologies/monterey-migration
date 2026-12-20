# DESIGN — OCLP Monterey migration package

## 0.2.0 addendum (builder hand, 2026-12-20): phase S, space

Rig phase A of 0.1.0 stopped correctly: MacBookAir5,2, Catalina
10.15.8, 12 GB free against the 60 GB floor on the Catalina
container, nothing changed. Justin ruled 2026-12-20 01:37 EST to
automate container grow +100 GB and build and publish 0.2.0; this
build is the build half only, staged for a different verifier and
publisher.

Deviation, plainly: the Catalina container cannot grow into the
space a further external1TB shrink would free. The external GPT
order is EFI, external1TB HFS+, Catalina APFS container, Ubuntu
CoreStorage, Apple_Boot; the Catalina container was inserted
immediately after external1TB, so freed space precedes it and an
APFS container grows only forward, toward Ubuntu. Phase S instead
shrinks external1TB by a further 100 GB and creates a new APFS
container holding the Monterey volume in the freed space, between
external1TB and the Catalina container. Same +100 GB, same
rollback (boot Catalina; delete the Monterey volume/container).
One command, runtime-discovered partition identifier, typed ARM,
identity fingerprint re-verified immediately before the write,
partition table read back after it, no retry, no second shrink
(state file plus marker guard). external1TB must show 150 GB free
before the shrink (100 GB shrink plus 50 GB margin left on
external1TB). Phase A floors on the Monterey container when
provisioned and otherwise stops directing the owner to phase S;
phase B reuses a provisioned Monterey volume with no addVolume
and keeps the legacy addVolume route only when no Monterey volume
exists and the Catalina container meets the floor. Backup wording
distinguishes no backup visible to this Catalina system from no
backup existing; no earlier backup is claimed to cover Catalina.
All 0.1.0 pins, permanent flags, and phases C/D stand, with
PHASE-C target-volume wording updated for the two-container
layout. The 0.1.0 design record follows unchanged.

Verifier fix rebuild (same day, staged zip superseded): staging
moved off the Catalina container on the space route. Downloads,
the expanded installer app, and OpenCore-Patcher.app stage on
external1TB (MontereyMigrationWork and Applications folders,
installer -target the external1TB mount), gated before ARM on
external1TB free space against downloads still missing plus both
app budgets plus margin (32,647,310,146 bytes in phase A,
19,500,000,000 in phase B); the Monterey volume is never a
staging area because phase C requires it empty or near-empty, and
the legacy route keeps home and /Applications staging under the
same budget gate. Post-surgery read-back identity is by substance
(type, name, exact size, exact adjacent index), accepting
identifier renumbering after partition insertion, with marker and
state reconciliation on an already-provisioned re-run. The layout
Catalina container must equal the boot container in phases S, A,
and B. Typed ARM, OVERRIDE, menu, and device confirmations match
exactly with no whitespace padding, and test hooks are inert
without a home-folder test-mode marker file.

---

Authorization: Justin Spencer Smith, 2026-12-19 23:33 EST, "Begin
designing that migration and publish to JavaDistro when ready." This
document and package are the build half only. Publication happens
later by the coordinator after independent verification. No rig
execution is authorized by this build. The OCLP lane foreclosed in
changes/0075 is reopened by that ruling; the Catalina package
remains the official-support default and the rollback.

Rig: MacBookAir5,2 (MacBook Air 13-inch, Mid 2012), 4 GB RAM, Intel
HD Graphics 4000. Catalina 10.15.7 is the highest official macOS and
now runs from the external APFS volume Catalina-External. Internal
disk holds High Sierra; the external 1 TB disk also holds
external1TB data and an Ubuntu partition. None of those surfaces is
written by this package.

## Target and evidence

| Item | Value | Source |
|---|---|---|
| Target OS | macOS Monterey 12.7.6, build 21H1320, released 2024-07-29, final Monterey, no security updates since | Apple https://support.apple.com/en-ca/109033 and https://support.apple.com/en-gb/120910 |
| InstallAssistant.pkg | 12,409,187,001 bytes, SHA-1 c6c739887291bb4ac38f62e98a783ea078c7a529, Apple CDN payload via AppleDB metadata | OCLP 2.5.1 acquisition route; pinned URL in PIN.md |
| Model support | MacBookAir5,2 OCLP-supported; HD 4000 root patches required on Monterey; SIP lowered permanently (csr-active-config 0x803); amfi=0x80 or AMFIPass stage-dependent; SecureBootModel Disabled | https://dortania.github.io/OpenCore-Legacy-Patcher/MONTEREY-DROP.html and POST-INSTALL.html |
| OCLP | 2.5.1 stable (2026-09-19), OpenCore-Patcher.pkg 738,123,145 bytes, SHA-256 e4b65f633f97818b26135ba19e528e59dd100a986cf11bdcde62ef51f1e1603a, matching the GitHub asset digest | https://github.com/dortania/OpenCore-Legacy-Patcher/releases/download/2.5.1/OpenCore-Patcher.pkg |
| OCLP signer | Developer ID Installer: Mykola Grymalyuk (S74BDJXQMD), notarized — third-party reported, therefore gated at runtime by pkgutil --check-signature with STOP on mismatch | Researcher evidence; runtime gate is the authority |
| Update behaviour | Root patches wiped by macOS updates, reapply required; delta updates unavailable, full about 12 GB downloads | OCLP post-install documentation |
| Why not newer | Ventura and later need AVX2 workarounds on Ivy Bridge (no AVX2 in this CPU); Sonoma and Sequoia are heavier on 4 GB, Sequoia adds MetallibSupportPkg. Monterey is the practical ceiling | OCLP documentation; estate kit rule 4–8 GB RAM to Monterey |
| Why not Big Sur | Big Sur keeps full SIP but is older; Temurin supported-platform floor is macOS 12 by vendor policy, so Big Sur does not unlock current Java | Vendor policy; researcher evidence |

Design choice, installer acquisition: direct pinned fetch of
InstallAssistant.pkg from the Apple CDN URL in PIN.md, verified by
size, SHA-1, pkgutil Apple signer, installed-app identity, and
Apple-anchor codesign on the installer app. Chosen over driving the
OCLP GUI download because it is scriptable and gateable. The OCLP
GUI route (Create macOS Installer, same Apple CDN payload via
AppleDB) is the documented fallback in PIN.md, usable only on the
owner's ruling if the pinned URL is retired. The scripts never
switch routes on their own; a pin mismatch is a STOP.

Design choice, volume placement: a new APFS volume named Monterey
in the same external container as Catalina-External. No partition
surgery, no shrink, no conversion, no whole-disk erase. The 60 GB
free-space floor on that container is the gate: Monterey install
about 26 GB, staged installer app about 12 GB, one future full
update download about 12 GB, root-patch payloads, APFS snapshots,
and swap headroom on 4 GB RAM. If the container cannot show 60 GB
free, phase A and phase B STOP and name it; making room is a
separate owner ruling, never scripted deletion.

Design choice, OpenCore placement: the external disk EFI partition,
identity recorded by phase B, installed through the OCLP GUI in
phase C. The internal disk boot path stays Apple-clean, so High
Sierra rollback never depends on OpenCore health. Making OpenCore
the default boot is excluded; it needs a separate ruling after a
phase D pass.

## Phased procedure

- **Phase A (script, Catalina):** inventory and gates, dry run,
  typed ARM, fetch both pinned artifacts to the work dir, verify
  size, hash, and signature for both. Writes: work dir and logs
  only.
- **Phase B (script, Catalina):** gates again, USB fingerprint,
  dry run, typed ARM plus typed device confirmation, re-verify
  artifacts, install installer app and OCLP app, re-verify USB
  fingerprint immediately before createinstallmedia erases that USB
  device only, add the Monterey APFS volume, record the EFI
  partition identity. Writes: /Applications (two apps), the named
  USB device, one new APFS volume.
- **Phase C (Justin's hands):** PHASE-C.md screen by screen — OCLP
  GUI build, install OpenCore to the recorded external EFI, Option
  boot to EFI Boot, OpenCore picker to Install macOS Monterey,
  Disk Utility volume verification (no changes there), install to
  the Monterey volume only, Setup Assistant, root patches, reboot.
  Each screen states the expected result and the stop condition.
- **Phase D (script, Monterey):** read-only verification with PASS,
  FAIL, WARN, and MANUAL lines: model, OS 12.7.x, build, RAM warn,
  HD 4000 Metal, SIP lowered warn, Wi-Fi, Bluetooth, audio, manual
  sleep-wake, JavaDistro presence. Non-zero exit on any FAIL.

## Rig gate sequence for Justin

1. Refresh in JavaDistro after publication; Monterey Migration
   appears (Utilities, testing, floor 10.15). Download; pin must
   verify; unzip; right-click MontereyMigration.app, Open.
2. Menu R: read README permanent flags. Menu A: dry run. Expected:
   every gate PASS or named WARN (RAM 4 GB warn, backup warn if
   stale), plan naming both fetches, prompt for ARM. Stop on any
   STOP line; report it exactly.
3. Type ARM (and OVERRIDE only if the backup gate warned). Expected:
   about 13 GB downloaded, four PASS gate lines (two pins, two
   signatures), Phase A resolved. Stop on any pin or signature
   STOP; do not hunt for substitute artifacts.
4. Connect a 16–256 GB USB device that may be erased. Menu B lists
   external disks and prompts for the exact whole-disk identifier
   (for example /dev/disk3); naming nothing is a STOP.
   Expected dry run: fingerprint line matching the physical device
   (media name, size), plan naming the erase and the volume add.
   Stop if the fingerprint names any other device.
5. Type ARM, then type the exact device identifier. Admin password
   prompts are expected twice. Expected: installer-app PASS, OCLP
   app PASS, fingerprint PASS, media PASS, target-volume PASS, EFI
   partition recorded, Phase B resolved.
6. Phase C steps 1–19 in PHASE-C.md, in order, stop conditions
   binding.
7. Phase D on Monterey. Expected: PASS summary with RAM and SIP
   warnings and one MANUAL sleep-wake check. Any FAIL line stops
   the migration at working; Catalina remains the fallback and the
   FAIL lines are the report.

## Rollback

Reboot holding Option; pick Catalina-External or High Sierra.
Monterey and OpenCore are bypassed. Removal: delete the Monterey
APFS volume only from Catalina Disk Utility (never the container,
never the disk); mount the recorded external EFI partition and
delete the EFI/OC and EFI/BOOT folders OCLP installed, stopping to
inspect if anything else is present. Full steps in README.md.

## Permanent flags

Unsupported by Apple on this model. SIP lowered permanently on the
Monterey volume. Root patches wiped by every macOS update, reapply
required. No delta updates; full about 12 GB downloads. Monterey
security frozen 2024-07-29. Four GB RAM and USB hard-disk
performance limits. External drive must stay connected to boot
Monterey. Unsigned Academy tooling, testing status.

## Risks

- The Catalina container may not have 60 GB free (100 GB container,
  Catalina installed). The gate STOPs and names it; the remedy is
  an owner ruling on space, not scripted deletion. This is the
  most likely first STOP.
- The pinned InstallAssistant CDN URL may be retired by Apple. The
  package STOPs; the OCLP GUI fallback needs an owner ruling.
- The OCLP signer is third-party reported. The runtime pkgutil gate
  is the authority; a mismatch STOPs before any use.
- InstallAssistant.pkg installing cleanly on Catalina 10.15.7 and
  createinstallmedia running from it are expected but unproven
  until the rig run.
- OCLP GUI screens may differ in wording from PHASE-C.md. The stop
  conditions are written against meaning, not exact labels; a
  screen that cannot be matched is a stop.
- Root patching, sleep-wake, Wi-Fi, Bluetooth, and audio on this
  exact unit are unproven until phase D read-back.
- A Monterey update accepted casually wipes root patches and can
  leave the volume unaccelerated or unbootable until repatched.
  The README and phase C state this at every surface.
- APFS volume sharing means Monterey snapshots and swap compete
  with Catalina for container space; the 60 GB floor is the buffer,
  not a guarantee.

## Not proven until rig read-back

Everything past the off-machine gate tests: both downloads at
pinned size and hash on the rig, both signature gates against the
real packages, installer app identity on Catalina, USB media
creation, volume add in the real container, OCLP build and EFI
install, OpenCore boot, Monterey install to the Monterey volume,
root patches, graphics acceleration, Wi-Fi, Bluetooth, audio,
sleep-wake, JavaDistro launch on Monterey, and rollback by
Option-boot. Off-machine tests prove gate logic only. Status
remains working until phase D passes on the rig.
