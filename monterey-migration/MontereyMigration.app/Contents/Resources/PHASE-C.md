# Phase C — boot selection only

Preconditions: phase S resolved (Monterey container provisioned
on the external disk), phase A verified, phase B resolved
(OpenCore installed to the external disk EFI partition by command
line, installer media ready on its own JHFS+ partition on the
external 1 TB disk, Monterey volume ready,
MontereyMigration.app staged in the staging work dir phase B
printed — `/Volumes/external1TB/MontereyMigrationWork`, or
`/Volumes/external1TB/AcademyCatalinaUpgrade/MontereyMigrationWork`
when the volume root was not user-writable). Catalina boots
from the internal disk and stays untouched throughout.

There is no OCLP GUI step and no Disk Utility step in phase C.
Your hands are boot selection and the Apple installer screens
only. Every screen below states what to expect and when to stop.
Do not improvise past a stop condition; report the exact screen.

## C1. Boot the installer through OpenCore

1. Shut down. Keep the external 1 TB disk connected — it holds
   OpenCore, the Install macOS Monterey installer partition,
   and the Monterey target volume — and AC power plugged in.
   No removable installer device exists in this route.
2. Power on holding Option until the boot picker appears.
   Expected: Macintosh HD (Catalina, internal disk), EFI Boot
   (OpenCore on the external disk), and Install macOS Monterey
   (the installer partition on the external disk) among the
   choices. There is no external
   Catalina volume on this rig; if a picker entry suggests one,
   stop and report the exact entries.
3. Pick EFI Boot. Expected: the OpenCore picker, listing
   Macintosh HD, Install macOS Monterey, and Monterey.
4. Pick Install macOS Monterey. Expected: the macOS Recovery /
   installer environment boots from the installer partition on
   the external disk, through OpenCore. This
   takes minutes on this hardware; unaccelerated graphics are
   normal before root patches.
   Stop if: the machine boots straight to Catalina, shows a
   prohibitory sign, or the OpenCore picker never appears.
   Rollback is Option-boot Macintosh HD; report the exact screen.

## C2. Install to the Monterey volume

5. In the installer, choose Install macOS Monterey, continue
   through the license screens, and at target selection pick the
   volume named **Monterey** — the APFS volume phase S
   provisioned on the external disk. Never pick Macintosh HD,
   external1TB, or Ubuntu; if Monterey is not offered as a
   target, stop and report the exact target list. Do not erase,
   partition, or create anything in the installer.
6. Let the install run. The machine reboots several times; each
   time it must come back through OpenCore. If a reboot lands on
   the Option picker or Catalina, hold Option, pick EFI Boot,
   then pick the Monterey installer entry (it may be named
   macOS Installer or Monterey) and let it continue. Do not pick
   Macintosh HD mid-install except to abort and report.
   Stop if: the installer reports it cannot install on this
   computer, cannot verify, or the target volume is locked or
   missing. Report the exact message.

## C3. First Monterey boot

7. When installation completes, boot through OpenCore (Option,
   EFI Boot) and pick **Monterey**. Expected: Monterey Setup
   Assistant, then the desktop, unaccelerated (no Metal yet —
   root patches are phase E) and possibly without Wi-Fi
   acceleration. That is expected, not a defect.
8. Confirm external1TB is mounted (it should appear as a volume;
   the MontereyMigrationWork folder is on it). If external1TB
   does not mount on Monterey, stop and report; phase E needs the
   pinned package staged there. Do not initialize or erase
   anything if prompted — decline and report the exact prompt.
9. Run phase E from the staged app by command line. In Terminal:

   `bash /Volumes/external1TB/MontereyMigrationWork/MontereyMigration.app/Contents/Resources/MontereyMigration.command`

   If phase B printed the AcademyCatalinaUpgrade staging route,
   the path is instead
   `bash /Volumes/external1TB/AcademyCatalinaUpgrade/MontereyMigrationWork/MontereyMigration.app/Contents/Resources/MontereyMigration.command`

   then choose E at the menu, read the dry run, type ARM, and
   enter the admin password where sudo asks. Phase E installs
   the pinned OpenCore-Patcher.pkg to the Monterey system volume
   and applies root patches with `OpenCore-Patcher
   --patch_sys_vol`, recording patched only on positive output
   evidence. No OCLP window opens during phase E; if one does,
   stop and report it — that is not this package's route.
   (OCLP's auto-patcher LaunchAgent, installed as a phase E
   side effect, can prompt in a GUI window after future
   updates; same rule: stop, report, reapply with phase E.)
10. Reboot through OpenCore when phase E asks (Option, EFI Boot,
    Monterey). Expected: accelerated desktop. Then run phase D
    from the same staged app and report its summary line exactly.

## Stop conditions, any screen

- A target or picker entry you cannot match to Macintosh HD
  (internal Catalina), EFI Boot (external OpenCore), Install
  macOS Monterey (installer partition), or Monterey
  (external APFS volume):
  stop, photograph or transcribe the exact entries, report.
- Any prompt to initialize, erase, or format external1TB, Ubuntu,
  or the internal disk: decline, stop, report.
- Repeated reboot to Catalina without reaching the installer:
  stop after the second occurrence and report; do not keep
  retrying boot entries at random.
- Rollback at any point: Option-boot Macintosh HD. Catalina is
  untouched. Monterey deletion and OpenCore EFI removal are
  command-line procedures in README.md, owner-ruled, never
  improvised from installer screens.

## C4. Installer partition cleanup (after phase D passes)

Keeping the Install macOS Monterey partition is the recovery
route for reinstalling Monterey; it costs 20 GB of the
Monterey container's original 100 GB. Reclaim is owner-ruled
and command-line only, after phase D passes and Monterey has
rebooted cleanly through OpenCore. Read identifiers live from
`diskutil list` — never from memory or an old log — identify
the JHFS+ partition named Install macOS Monterey on the
external disk and the Monterey container's physical store,
then run exactly:

`sudo diskutil eraseVolume free none <installer-partition-id>`

`sudo diskutil apfs resizeContainer <Monterey-container-store-id> 0`

Verify with `diskutil apfs list` that the Monterey container
ceiling grew back to about 100 GB and the Monterey volume is
untouched. Never eraseVolume external1TB, Ubuntu, either
booter, the Monterey APFS partition, or anything on the
internal disk. No phase runs this cleanup automatically;
phase D prints the same gate.
