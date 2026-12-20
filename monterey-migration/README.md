# macOS Monterey Migration — MacBookAir5,2 (0.2.0, testing)

Detroit Automation Academy tooling for one machine: the MacBook Air
(13-inch, Mid 2012), model MacBookAir5,2, 4 GB RAM, Intel HD Graphics
4000, currently running macOS Catalina 10.15.7 on an external APFS
volume. Catalina is the newest macOS Apple supports on this model.
This package installs macOS Monterey 12.7.6 (build 21H1320) to an
APFS volume named Monterey on the external disk, booted through
OpenCore Legacy Patcher (OCLP) 2.5.1. Version 0.2.0 adds phase S,
the space phase: on the rig, phase A of 0.1.0 stopped correctly
with 12 GB free against the 60 GB floor on the 100 GB Catalina
container, so space must be made before phases A and B can run. The
internal High Sierra disk and the Ubuntu partition are never
touched. The Catalina container partition is never resized or
erased; on the space route phases A and B stage downloads and both
apps on external1TB, not on the Catalina container, which receives
only small logs and state. Status: testing. Phase A of 0.1.0 was
rig-run and stopped correctly on space as recorded above; 0.2.0
and phase S have not been rig-run yet. The verdict is the owner's
read-back.

## Space phase and the second-container deviation

Deviation from the 0.1.0 same-container design, stated plainly:
the Catalina container sits immediately after external1TB in the
external partition table (external1TB, then the Catalina
container, then the Ubuntu partition), so space freed by
shrinking external1TB precedes the Catalina container, and an
APFS container grows only forward, toward Ubuntu. The Catalina
container cannot grow into that freed space. Phase S therefore
shrinks external1TB by a further 100 GB and creates a new APFS
container holding the Monterey volume in the freed space, between
external1TB and the Catalina container. Same +100 GB, same
rollback: boot Catalina and delete the Monterey volume/container.
Phase S writes no partition except external1TB's shrink; the
Catalina container partition, the Ubuntu partition, and the
internal disk are not written, and external1TB data is untouched
beyond the phase's marker file. If the Catalina container
already shows 60 GB free, phase S reports itself unnecessary and
writes nothing, and phase B adds the Monterey volume there as in
0.1.0. If the Monterey container is already provisioned in the
recorded adjacent position, phase S reports that, reconciles any
stale marker or partial state from a previous read-back stop, and
shrinks nothing; it never shrinks twice.

Staging follows the route. On the space route the Catalina
container still has only its recorded 12 GB free, so phases A and
B stage everything on external1TB: downloads in
/Volumes/external1TB/MontereyMigrationWork, the Monterey installer
app and OpenCore-Patcher.app under /Volumes/external1TB/Applications
(installer -target /Volumes/external1TB). The Monterey volume
itself is never a staging area; it must reach phase C empty or
near-empty. A staging free-space gate runs in the dry run of
phases A and B on the actual staging volume: downloads still
missing (13,147,310,146 bytes for both) plus the installer app
budget (13,000,000,000 bytes) plus OpenCore-Patcher.app
(1,500,000,000 bytes) plus a 5,000,000,000-byte margin, which is
32,647,310,146 bytes required in phase A with nothing downloaded
yet and 19,500,000,000 bytes in phase B. Insufficient staging
space stops with figures before ARM; staging never falls back to
the Catalina container on the space route. Phase S already
guarantees at least 50 GB free remains on external1TB after the
shrink, so the staging budget fits the recorded layout. On the
legacy route staging stays in ~/MontereyMigrationWork and
/Applications on the Catalina container, gated against the same
budget, which its 60 GB floor already exceeds. Staging paths are
recorded in the state file by phases A and B.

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

- **Phase S — space.** Run first when phase A stops on space. Dry
  run: read-only layout inventory (partition order and adjacency
  from diskutil), every gate, and the exact planned command with
  byte sizes. Type ARM to run the one resizeVolume command
  described above; the external1TB identity fingerprint, free
  space, adjacency, and boot-container identity are re-verified
  immediately before the write and the partition table is read
  back after it. Read-back identity is by substance, not BSD name:
  partition insertion may renumber identifiers (for example Ubuntu
  disk2s4 to disk2s7, the Catalina container disk3 to disk5), and
  that is accepted when type, name, exact size, and exact adjacent
  order verify. Any substantive mismatch stops with exact figures;
  there is no retry and no second shrink.
- **Phase A — fetch and verify.** Dry run: inventory and gates
  (exact model, Catalina 10.15.x, AC power, RAM report, 60 GB free
  floor on the target container — the Monterey container when
  phase S provisioned it — backup recency). If no Monterey
  container is provisioned and the Catalina container is below the
  floor, phase A stops and directs you to phase S first. The dry
  run names the staging route, work dir, and both staged app paths
  and gates staging free space as described above. Type ARM to
  download both pinned artifacts into the staging work dir and
  verify them. No partition or system change.
- **Phase B — installer media and volume.** Dry run first. You name
  the exact USB device (16–256 GB, external, USB protocol); the
  script fingerprints it, resolves the mounted USB volume and
  verifies in the dry run, before ARM, that the volume belongs to
  that fingerprinted device (however the volume was named), and
  re-verifies the fingerprint immediately before createinstallmedia
  erases that device and only that device. It always installs the
  pinned Monterey installer and OpenCore-Patcher packages over any
  pre-existing staged apps, at the staging paths named in the dry
  run (external1TB/Applications on the space route, /Applications
  on the legacy route), and gates both app versions exactly, then
  ensures the Monterey volume: a volume phase S provisioned in its
  own container is verified and reused with no addVolume; only
  when no Monterey volume exists does phase B add one to the
  Catalina container. Typed ARM plus a second typed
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
Downloads and staged apps live at the staging paths recorded in
the state file: on the space route
/Volumes/external1TB/MontereyMigrationWork and
/Volumes/external1TB/Applications (about 27 GB on external1TB,
none of it on the Catalina container); on the legacy route
~/MontereyMigrationWork and /Applications (about 27 GB of Catalina
container space). After a phase D pass, delete the staging work
dir and both staged apps to reclaim that space on whichever volume
holds them; everything can be re-fetched by phase A if ever needed
again. Do not delete staging before phase C finishes: phase C
opens OpenCore-Patcher.app from its staged location.

## Gates, all fail-closed

Exact model MacBookAir5,2. Starting OS Catalina 10.15.x for phases
S, A, and B; Monterey 12.7.x for phase D. AC power required. RAM
under 8 GB warns and continues — this rig has 4 GB by design.
Free-space floor 60 GB on the target container (install about
26 GB, staged installer about 12 GB, one future full update about
12 GB, patches, snapshots, swap). On this rig the Catalina
container showed 12 GB free against that floor, which is why
0.2.0 adds phase S. external1TB must show at least 150 GB free
before phase S shrinks it: the 100 GB shrink plus a 50 GB margin
so external1TB keeps at least 50 GB free afterward, which also
covers the staging budget. The staging gate described above runs
before ARM in phases A and B on the actual staging volume. The
layout's Catalina container must be the container this Catalina
system booted from, or phases S, A, and B stop on boot-container
mismatch. Time Machine backup under 7 days old as visible to this
Catalina system, or a typed OVERRIDE. No backup visible to this
system does not prove no backup exists elsewhere, and no earlier
backup is claimed to cover the current Catalina system. Dry run
is the default everywhere; typed ARM, exactly, with no padding,
before any write. The package never erases a whole disk, never
converts a filesystem, and never writes the internal disk or the
Ubuntu partition. The only partition change is the single phase S
shrink of external1TB; the other writes are the staging downloads
and staged apps, the phase S marker on external1TB, logs and
state, the legacy-route Monterey volume add, and
createinstallmedia erasing the one named, fingerprinted USB
device. Off-machine test hooks (MONTEREY_TEST_* readings and path
redirects) ship in the scripts but are inert unless a test-mode
marker file exists in the home folder; never create
~/.academy-monterey-migration-test-mode on the rig. Environment
alone cannot trigger them, the pins have no override, and ARM is
always typed.

## Rollback

1. Reboot holding Option. Pick Catalina-External for Catalina, or
   the High Sierra volume for the internal rig. Monterey and
   OpenCore are bypassed entirely; nothing needs repair.
2. To remove Monterey: boot Catalina, open Disk Utility, and
   delete the Monterey volume, then its container when Disk
   Utility offers container deletion for that Monterey container
   only (space-phase route), or delete the Monterey volume only
   when it shares the Catalina container (legacy route). Never
   delete the Ubuntu partition, external1TB, or the Catalina
   container, and never erase the disk; Catalina-External lives in
   the Catalina container.
3. To remove OpenCore: boot Catalina, mount the external disk EFI
   partition recorded in the phase B state file
   (diskutil mount <efi-partition>), and delete the EFI/OC folder
   and EFI/BOOT folder that OCLP installed there. If any other
   folder is present, stop and inspect before deleting anything.
   Unmount with diskutil unmount. Option-boot then offers only the
   Apple volumes again.
4. The USB installer media can be erased in Disk Utility at any
   time; nothing on it is needed after install. The staging work
   dir and staged apps can be deleted from their recorded staging
   paths once Monterey is removed or phase D has passed.
5. Redo after rollback is not automated. Deleting the Monterey
   container does not grow external1TB back, so a second phase S
   run would shrink it again and the recorded size-class gate
   refuses that. A redo first needs an owner ruling and manual
   restoration of external1TB to its recorded size class in Disk
   Utility, then owner cleanup of the guards: confirm with
   diskutil list and diskutil apfs list that no Monterey container
   exists, move ~/Library/Logs/AcademyMontereyMigration/state.txt
   aside, and remove /Volumes/external1TB/.AcademyMontereySpace if
   present. Only then re-run the phase S dry run and read every
   line before ARM. Never clear those guards while a Monterey
   container still exists.

## License

Academy-original tooling under the Academy License (revocable).
Apple and OpenCore Legacy Patcher artifacts are fetched at runtime
under their own licenses and are not part of this package.
