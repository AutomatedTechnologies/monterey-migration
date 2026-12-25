# macOS Monterey Migration — MacBookAir5,2 (0.2.7, testing)

Detroit Automation Academy tooling for one machine: the MacBook Air
(13-inch, Mid 2012), model MacBookAir5,2, 4 GB RAM, Intel HD
Graphics 4000. Catalina 10.15.8 boots from the **internal** disk
(60.7 GB physical; APFS container ceiling 60,456,656,896 bytes,
12,734,033,920 bytes not allocated at the 2026-12-20 inventory).
Catalina is the newest macOS Apple supports on this model. This
package installs macOS Monterey 12.7.6 (build 21H1320) to a new
APFS volume named Monterey on the external 1 TB disk, booted
through OpenCore Legacy Patcher (OCLP) 2.5.1.

**Command line only.** Every step except boot selection is a
scripted phase with gates, a dry run, a typed ARM, and read-back.
There is no OCLP GUI step anywhere: OpenCore is built with the
OCLP command line (`--build --model MacBookAir5,2 --disable_sip
--disable_smb`; both disable flags are required in OCLP 2.5.1,
whose build handler otherwise overrides SIP and SecureBootModel
back on) and installed to the external EFI partition by
phase B; root patches are applied with the OCLP command line by
phase E. Your hands: typed ARM/OVERRIDE confirmations, the admin
password where sudo asks, and phase C boot-selection screens
(Option key, EFI Boot, Install macOS Monterey, Monterey target).
Named exceptions to command-line-only, exhaustive: phase C
installer/Setup Assistant screens (boot selection), the
optional double-click app launch that opens Terminal (the
command-line route below bypasses it), and phase D's physical
sleep/wake lid check plus any audio/JavaDistro launch check
you choose to do by hand — phase D does not assign those.

Status: **testing**. Version 0.2.0 stopped on the rig at the menu
on 2026-12-20 because its layout model was wrong (it modeled an
external Catalina container that does not exist); nothing was
changed. 0.2.1 dry-ran clean on the rig 2026-12-20 13:44 EST
(every gate PASS) and then stopped after ARM+OVERRIDE: its
space marker at the external1TB volume root was
permission-denied, because that root is not user-writable, and
the dry run had never probed writability. Nothing was changed.
0.2.2 is the remedy: the marker lives in the state dir bound by
UUIDs and planned-command hash, every user-writable write target in every phase is probed
writable in that phase's dry run before ARM, and sudo write
targets (staged apps, EFI copy, installer partition, root
patch) are
admin-gated in the dry run,
and the staging work dir resolves through a probed fallback
chain (existing MontereyMigrationWork, then inside the existing
AcademyCatalinaUpgrade folder, then a root-writable create,
then sudo mkdir+chown of the package folder only). 0.2.3 was
the identity re-deploy (both version strings read the catalogue
version; native Mach-O launcher stub). 0.2.4 was the conversion
gate and completion remedy: phase S 0.2.2 resizeStack wedged
3h20 on the rig on 2026-12-20 because external1TB CoreStorage
encryption conversion was incomplete (Converting (forward),
4%) and no gate read Conversion Status. A controlled reboot
cleared the wedge with the LV shrink committed (849,489,629,184
bytes), the PV still unshrunk (949,860,909,056 bytes), LVG free
space about 100 GB, and no Monterey partition. Phase S now
requires Conversion Status Complete in the dry run and again
in the pre-write fingerprint re-read, with no override, and
recognizes that exact partial state (bound marker, LV shrunk
class, PV unshrunk class, LVG free space 95-105 GB, no Monterey
partition, conversion Complete) and completes it with the
documented resizePV verb plus an APFS Monterey triplet,
fail-closed with ARM, fingerprint, and read-back. resizePV is
documented for exactly this state and is not rig-proven; any
mismatch is a partial STOP with no retry. It has not been
rig-proven 2026-12-24: phase S completed, Monterey container
disk5 (100.0 GB), volume disk5s1, space-readback PASS. 0.2.5 is
the signature-gate remedy: phase A STOPped on the rig
2026-12-24 because the OCLP gate grepped Catalina
pkgutil --check-signature output for a notarization line
Catalina never prints; the artifact was sound (pin and signer
matched, spctl accepted / Notarized Developer ID). The gate now
reads notarization from spctl --assess --type install -v.
Phase A then resolved on the rig 2026-12-25 (both artifacts
pinned and verified). Phase B 0.2.5 stopped the same day: it
demanded a removable installer device of at least 16 GB, an
artificial barrier — the 1 TB disk already in play holds the
target container, the EFI partition, and 642 GB free staging.
0.2.6 is the remedy: installer media is a 20 GB JHFS+ partition
carved from the Monterey container on that same disk (the
container shrinks 100 GB to 80 GB; the target volume keeps
about 79 GB free against the 60 GB floor). No removable device
is required, asked for, or accepted. The media partition is
JHFS+, never an APFS volume: createinstallmedia rejects APFS
volumes ("APFS disks may not be used as bootable install
media"). 0.2.6 also repairs the .command executable bit at the
mechanism: the zip carries mode 0100755 for every .command
(gate-asserted on the assembled bytes), and the launcher
restores +x on the bundled scripts before opening Terminal, so
an extractor that drops Unix modes cannot strand the menu.
Phase B 0.2.6 then stopped on the rig 2026-12-25 after every
gate passed and ARM/OVERRIDE/MontereyInstaller were typed:
installing the pinned InstallAssistant.pkg onto the external
HFS+ staging volume failed running the package scripts ("An
error occurred while running scripts from the package
InstallAssistant.pkg"). No volume or media change was made.
Staging both pinned packages through their install scripts
onto a non-boot volume was the design defect. 0.2.7 is the
remedy: phase B expands each pinned package payload script-free
with `pkgutil --expand-full` into an expansion folder inside
the staging work dir on external1TB (no package scripts, no
admin password for expansion), locates the app bundle exactly
once in the expanded payload, verifies it in staging, places
it with any pre-existing destination app moved aside to a
dated .previous- name (never merged or deleted), and verifies
destination identity again — all before the OpenCore build,
EFI install, installer-partition carve, or media creation, so
any staging failure STOPs with the prior app restored or
intact and no volume or media change. The verdict is the
owner's read-back.

## The rig layout this package verifies (2026-12-20 inventory)

Identifiers are discovered at runtime and never hardcoded; the
names and order below are what the gates verify.

- **Internal physical disk:** EFI partition, then one APFS
  container holding Macintosh HD - Data, Preboot, Recovery, VM,
  and Macintosh HD mounted at `/`. Catalina boots here. This disk
  is never resized or erased by any phase; state, logs, and
  the space-phase marker are written under
  ~/Library/Logs/AcademyMontereyMigration on it by design.
- **External physical disk (1.0 TB), on-disk order:** EFI
  partition; Apple_CoreStorage physical volume `external1TB`
  (about 949.9 GB); Apple_Boot `Boot OS X` (134.2 MB);
  Apple_CoreStorage physical volume `Ubuntu` (about 49.9 GB);
  Apple_Boot `Boot OS X` (134.2 MB). There is no APFS on this
  disk before phase S.
- **external1TB** is a CoreStorage logical volume (Apple_HFS,
  about 949.5 GB, unlocked encrypted) on its physical volume,
  mounted at `/Volumes/external1TB`. **Ubuntu** is likewise a
  logical volume (about 49.5 GB, unlocked encrypted) on its
  physical volume. The Ubuntu stack and both Apple_Boot booter
  partitions are never touched; they are accounted by count,
  size, and position in every read-back.
- After phase S, a new Apple_APFS partition (about 100 GB) sits
  between the external1TB physical volume and the Ubuntu physical
  volume, holding the Monterey container and volume. The booter
  that followed external1TB may move to the other side of the new
  partition; both orders are accepted, everything else must match.
- After phase B, one Apple_HFS (JHFS+) installer partition of
  about 20 GB sits immediately after the Monterey APFS
  partition — named MontereyInstaller before createinstallmedia,
  Install macOS Monterey after it — and the Monterey container
  ceiling is about 80 GB. That partition, in that position, with
  either name, is the only plain HFS partition the gates accept
  on this disk; anything else STOPs.

## Permanent flags — read before ARM

- **Unsupported by Apple.** Monterey does not support
  MacBookAir5,2. This is a patched install. Apple support will
  not help with it.
- **SIP lowered permanently on the Monterey volume.** The HD 4000
  graphics root patches require lowered System Integrity
  Protection (csr-active-config bytes 03080000, SecureBootModel
  Disabled). Phase B builds with `--disable_sip --disable_smb`
  and gates the built config.plist on exactly those values
  before any EFI copy; a build without them STOPs. That is a
  permanent security reduction on that volume, not a temporary
  install step.
- **Root patches are wiped by macOS updates.** Every Monterey
  update removes the graphics patches; the machine may boot
  unaccelerated until root patches are reapplied. Reapply with
  phase E after every update, every time.
- **No delta updates.** Updates on a patched install are full
  downloads of about 12 GB, not small deltas.
- **Monterey security is frozen.** 12.7.6 (2024-07-29) is the
  final Monterey release. No security updates have shipped since
  and none are expected. Every month, Monterey is one month
  staler.
- **4 GB RAM performance.** Monterey on 4 GB is slow and
  swap-heavy. Expect single-application work, long launches, and
  beachballs under memory pressure. The external disk must stay
  connected to boot Monterey.
- **Unsigned Academy tooling.** No Gatekeeper GUI step is
  assigned: run the menu from Terminal with
  `bash MontereyMigration.app/Contents/Resources/MontereyMigration.command`
  (adjust the path to where the app sits). Double-clicking the
  app, which opens Terminal, is an optional named exception.
  The scripts are readable in the bundle; read them before ARM.
- **external1TB does not grow back.** Phase S shrinks it by
  100 GB permanently as far as this package is concerned. Deleting
  Monterey later does not restore the space; reclaiming it is a
  separate owner-ruled operation this package does not automate.

## What is fetched, never redistributed

This package contains no Apple installer and no OCLP binary.
Phase A fetches both at runtime, pinned by size and hash, and
verifies package signatures before any use (see PIN.md):

- OpenCore-Patcher.pkg 2.5.1 from the dortania GitHub release.
  License is mixed (BSD-4 repository, GPL and Apple binaries
  bundled), which is why it is fetched, never mirrored here.
- InstallAssistant.pkg for Monterey 12.7.6 from Apple's CDN
  (swcdn.apple.com), pinned by size and SHA-1.

A pin or signature mismatch is a STOP. The package never searches
for an alternative artifact.

## Staging

Downloads and both staged apps live on external1TB, never on the
internal Catalina container (about 12.7 GB not allocated) and
never on the Monterey volume:

- Work dir: resolved and probed in the dry run —
  `/Volumes/external1TB/MontereyMigrationWork`, or
  `/Volumes/external1TB/AcademyCatalinaUpgrade/MontereyMigrationWork`
  when the volume root is not user-writable (rig evidence
  2026-12-20); the dry run prints the exact path and route
- Installer app: `/Volumes/external1TB/Applications/Install macOS Monterey.app`
- OpenCore-Patcher.app: `/Volumes/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app`
  (phase B places the verified app there by script-free package
  expansion; no Applications alias is created by staging and
  phase B never uses or gates on an alias path, so A/B re-runs
  are not stranded by one)
- Expansion folders `.expand-InstallAssistant` and
  `.expand-OpenCore-Patcher` inside the work dir during phase B
  staging only; removed after verified placement, removed and
  recreated at the next phase B staging if a stopped run left
  one (its measured size is credited in the phase B staging
  budget). A moved-aside prior app stays beside its destination
  as `<app>.previous-<date-time>`; this package never deletes
  it.
- OpenCore build output: `Build-Folder/OpenCore-Build` inside
  the resolved staging work dir
- A copy of MontereyMigration.app in the work dir, so phases E
  and D run from external1TB after Monterey first boots.

A staging free-space gate runs in the dry run of phases A and B
on external1TB: downloads still missing (13,147,310,146 bytes for
both) plus the installer app budget (13,000,000,000 bytes) plus
OpenCore-Patcher.app (1,500,000,000 bytes) plus a
5,000,000,000-byte margin — 32,647,310,146 bytes required in
phase A with nothing downloaded yet, 19,500,000,000 bytes in
phase B. Insufficient staging space stops with figures before
ARM; staging never falls back to the internal container. Phase S
already requires at least 150 GB free inside external1TB before
shrinking, so at least 50 GB remains after.

## Phases

Run them in order S, A, B, C, E, D. Phases A and B before
Monterey is provisioned stop plainly: run phase S first.

- **Phase S — space.** Dry run: read-only layout inventory
  (physical/virtual/synthesized disks distinguished, on-disk
  partition order, CoreStorage stacks cross-checked across
  `diskutil list`, `diskutil apfs list`, `diskutil coreStorage
  list`, `diskutil info`, and `df`), every gate, and the exact
  planned command with byte sizes. Gates include: exact model,
  Catalina 10.15.x, AC power; external1TB mounted at
  `/Volumes/external1TB`, External, HFS+, about 949.5 GB logical
  volume class (an already-shrunk about 849 GB class without
  Monterey provisioned is a STOP); at least 150 GB free inside
  external1TB by `df`; Ubuntu stack present exactly once; no
  Monterey provisioned; marker/state double-shrink guards; live
  Time Machine destination and latest-backup reporting with typed
  OVERRIDE when the backup gate warns. Type ARM to run the one
  surgery command:

  `diskutil coreStorage resizeStack <LV-UUID> <PV-UUID> <new-LV-bytes>B APFS Monterey 0b`

  where new LV bytes is the current external1TB logical volume
  size minus 100,000,000,000. This is the documented CoreStorage
  mechanism that shrinks the logical volume and its physical
  volume together, moves the associated booter, and creates the
  new APFS partition in the freed gap. The identity fingerprint
  (logical/physical volume identifiers and UUIDs, volume UUID,
  exact sizes, whole disk, Ubuntu stack, internal signature,
  booters, sequence) is re-verified immediately before the write.
  Read-back requires: external1TB logical and physical volumes
  each shrunk 95–105 GB; Monterey APFS partition between the
  external1TB and Ubuntu physical volumes with the Monterey
  volume present and at least 60 GB free; Ubuntu sizes unchanged;
  internal disk unchanged; booters accounted. Any mismatch stops
  as partial state with the marker left in place. There is no
  retry and no second shrink. If the command fails and read-back
  proves nothing changed, the marker is removed and re-running
  still requires an owner ruling first.
- **Phase A — fetch and verify.** Dry run: gates (exact model,
  Catalina 10.15.x, AC power, RAM report, full layout
  verification, 60 GB free floor on the Monterey container,
  staging budget, backup reporting). Type ARM to download both
  pinned artifacts into the staging work dir and verify size,
  hash, and signature. No partition or system change.
- **Phase B — installer media and OpenCore.** Dry run first.
  No removable device is used: installer media goes on the
  external 1 TB disk already in play. The dry run states the
  exact carve — shrink the Monterey container (100 GB class)
  to 80 GB with `diskutil apfs resizeContainer <container
  store> 80g JHFS+ MontereyInstaller 0`, adding one 20 GB
  JHFS+ partition named MontereyInstaller immediately after
  the container partition — and gates the floor: the Monterey
  target must keep at least 60 GB free in its container after
  the carve (about 79 GB on this rig), or phase B STOPs with
  the numbers before ARM. A partition left by a prior phase B
  run (MontereyInstaller, or Install macOS Monterey after
  media creation) is fingerprinted in the dry run — identifier,
  name, whole disk, location, JHFS+ filesystem, 16–24 GB size
  class, never the target volume identifier — and reused;
  no other volume is ever auto-picked, and no Disk Utility
  step is assigned. After ARM and a second typed confirmation
  naming the exact installer partition, phase B re-verifies
  both artifacts, stages the pinned installer app and
  OpenCore-Patcher.app onto external1TB by script-free package
  expansion (pkgutil --expand-full; package scripts never run;
  each app located exactly once in its expanded payload,
  verified in staging — installer app version 17.7.61 for
  Monterey 12.7.6 build 21H1320, createinstallmedia executable,
  SharedSupport.dmg at or above 8,000,000,000 bytes, total
  within budget, Apple codesign anchor, spctl execute;
  OpenCore-Patcher.app version exactly 2.5.1 — placed with any
  pre-existing app moved aside to a dated .previous- name, and
  verified again at the destination), builds OpenCore with the
  OCLP command line
  (`--build --model MacBookAir5,2 --disable_sip
  --disable_smb`), gates the built config.plist semantics
  (SecureBootModel Disabled, csr-active-config bytes 03080000)
  and a firmware boot path
  (System/Library/CoreServices/boot.efi or EFI/BOOT/BOOTx64.efi)
  before any EFI copy, then installs the built EFI payload onto
  the external physical disk's EFI partition (mount, copy,
  SHA-256 read-back of config.plist, OpenCore.efi, and the boot
  path, unmount; pre-existing payloads are moved aside, never
  deleted — a deviation from OCLP install.py, which deletes —
  bounded at fewer than 4 previous payloads with a free-space
  gate, because accumulation on the 209.7 MB EFI partition can
  fill it mid-copy; a pre-existing EFI/BOOT is moved aside only
  when the build contains EFI/BOOT, otherwise left untouched),
  copies MontereyMigration.app into the work dir, carves the
  installer partition if none exists (layout re-read and
  compared immediately before resizeContainer; read-back after
  it proves exactly one MontereyInstaller partition, target
  volume identifier unchanged, both CoreStorage stacks
  unchanged, floor still met), re-verifies the installer
  partition fingerprint immediately before `createinstallmedia`
  erases that partition and only that partition, and read-back
  verifies the volume renamed Install macOS Monterey with the
  installer app and a boot.efi at its root. The Monterey target
  volume is reused, never erased, and never given to
  createinstallmedia. Phase B never erases a whole disk.
- **Phase C — boot selection only.** PHASE-C.md, screen by
  screen: Option-boot EFI Boot on the external disk, pick Install
  macOS Monterey in the OpenCore picker, install to the Monterey
  volume, first-boot Monterey through OpenCore. No OCLP GUI, no
  Disk Utility.
- **Phase E — root patches, command line.** On Monterey, run
  from the staged app on external1TB. Dry run gates model,
  Monterey 12.7.x, AC, pinned package on external1TB, graphics
  state, and lowered SIP. Type ARM: the pinned
  OpenCore-Patcher.pkg installs to the Monterey system volume
  (app plus privileged helper), then `OpenCore-Patcher
  --patch_sys_vol` applies the HD 4000 root patches. OCLP
  2.5.1 exits 0 even when patching fails internally, so phase E
  records patched only on positive output evidence (patchset
  install, "- Patching complete", and reboot lines, no failure
  line); anything else STOPs as unproven. Side effect: OCLP
  also installs its auto-patcher LaunchAgent, which can prompt
  in a GUI window after future updates — that window is not
  this package's route; stop, report it, reapply with phase E.
  Reboot through OpenCore when asked. Re-run phase E after
  every Monterey update.
- **Phase D — verification.** Read-only on Monterey after phase E
  and a reboot: model, OS version and build, graphics Metal,
  SIP state, Wi-Fi, Bluetooth, audio, JavaDistro presence, and
  the named-exception physical sleep/wake lid check. Exits
  non-zero on any FAIL.

## Backup gate, stated honestly

Phases S, A, and B read `tmutil destinationinfo` and
`tmutil latestbackup` live on Catalina and report the actual
destination name, mount, and ID plus the latest backup visible
to this Catalina system and its age, or that none is visible.
At the 2026-12-20 inventory, Catalina reported destination
`external1TB` at `/Volumes/external1TB`; an earlier screenshot
showed a destination named `Ubuntu` with a 2026-12-19 backup.
That discrepancy is unresolved and this package does not guess:
it reports what tmutil shows at run time. A destination on
external1TB or Ubuntu sits on the external physical disk phase
S shrinks and repartitions, so the backup shares the surgery
disk: the gate WARNs and ARM requires a typed OVERRIDE however
recent that backup is. A visible backup is never claimed to
cover this Catalina system, and none visible does not prove
none exists elsewhere. When the gate warns, ARM requires a
typed OVERRIDE, logged in the state file.

## Rollback and removal

- **Rollback at any point:** reboot holding Option and pick
  Macintosh HD (Catalina, internal disk). Catalina is untouched
  by every phase. OpenCore on the external EFI partition does not
  change the internal disk's bootability.
- **Remove OpenCore from the external EFI:** boot Catalina, mount
  the external EFI partition by command line
  (`sudo diskutil mount <EFI-partition-id>`, identifier from
  `diskutil list` on the external physical disk), and delete the
  `EFI/OC` folder plus the `System` folder and `boot.efi` phase B
  copied there. Any `OC-previous-*`, `System-previous-*`,
  `BOOT-previous-*`, or `boot-previous-*.efi` payload phase B
  moved aside is yours to restore or delete; phase B STOPs
  before writing once 4 or more accumulate. Then unmount.
- **Shrunk but no Monterey container (partial phase S):** if
  read-back ever reports external1TB shrunk with no Monterey
  APFS container in the gap, stop and report exactly; creating
  the container by hand in the freed gap is an owner-ruled
  command-line act, not a re-run of phase S (no second shrink).
- **Remove Monterey:** boot Catalina and delete the Monterey
  volume and its container by command line with identifiers read
  live from `diskutil apfs list` (`diskutil apfs deleteVolume`,
  then `diskutil apfs deleteContainer` on the Monterey container
  only). Never delete Ubuntu, external1TB, either booter, or the
  internal container. Deleting Monterey does not grow external1TB
  back; the 100 GB stays unallocated until an owner-ruled
  operation reclaims it. This package does not automate removal.
- **Installer partition reclaim** after phase D passes and
  Monterey has rebooted cleanly through OpenCore: keeping the
  Install macOS Monterey partition is the recovery route for
  reinstalling Monterey. To reclaim its 20 GB into the Monterey
  container instead, read identifiers live from `diskutil list`
  (never from memory or an old log), then run exactly:
  `sudo diskutil eraseVolume free none <installer-partition-id>`
  followed by
  `sudo diskutil apfs resizeContainer <Monterey-container-store-id> 0`
  and verify with `diskutil apfs list` that the Monterey
  container ceiling grew back to about 100 GB. Phase D prints
  this gate; no phase runs it automatically.
- **Staging cleanup** after phase D passes: the work dir and
  staged apps on external1TB (about 25 GB) may be deleted by
  hand. Keep OpenCore-Patcher.pkg or the staged app if you want
  phase E reapply without re-downloading; phase E needs the
  pinned package in the work dir.

## Known limits, stated

- Script-free expansion staging (pkgutil --expand-full of both
  pinned packages in phase B, 0.2.7) is rig-unproven until it
  runs; the 0.2.6 package-script staging route failed on the
  rig and is removed. Staged and destination identity gates
  fail closed either way. Admin password prompts in phase B
  are expected for the EFI install, the installer partition
  carve and mount, and createinstallmedia, and may appear when
  placing a verified app if its destination folder is not
  user-writable; expansion itself needs none.
- The OCLP analytics opt-out phases B/E attempt
  (`DisableCrashAndAnalyticsReporting`) is best-effort, not
  proven: the preference may not flush before OCLP reads it.
- Phase E installs OCLP's auto-patcher LaunchAgent as an OCLP
  side effect; it can prompt in a GUI window after future
  updates. That window is not this package's route.
- The resizeStack APFS triplet, OCLP `--build` on Catalina,
  the resizeContainer installer carve, createinstallmedia on
  the carved JHFS+ partition, and `--patch_sys_vol` on this rig are
  rig-unproven until run; every phase fails closed.

## State and logs

State and per-phase logs live in
`~/Library/Logs/AcademyMontereyMigration` on the booted system.
Phase S also leaves a marker file in that state dir
(`space-phase.marker`, bound to the surgery disk by LV/PV/volume
UUIDs and the planned-command hash) while its surgery is
unproven; a leftover marker means partial state — report it,
do not delete it and re-run. A legacy marker at the external1TB
volume root from 0.2.1, if one ever exists, still guards.

## Test hooks — never on the rig

Off-machine gate tests use environment hooks that are inert
unless `~/.academy-monterey-migration-test-mode` exists. Never
create that marker on the rig. There are no owner device
inputs: no phase asks for, or accepts, a removable-media
device.
