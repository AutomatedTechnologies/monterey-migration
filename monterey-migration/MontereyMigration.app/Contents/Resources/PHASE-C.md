# Phase C — your hands, screen by screen

Preconditions: phase S resolved or reported unnecessary or already
provisioned (0.2.0 space phase), phase A verified, phase B resolved
(installer media ready, Monterey volume provisioned — in its own
container on the space-phase route, or added to the Catalina
container on the legacy route — OpenCore-Patcher.app installed at
its recorded staging path, EFI partition identity recorded in
~/Library/Logs/AcademyMontereyMigration/state.txt). Staging paths
are recorded in that state file: on the space-phase route the
downloads are in /Volumes/external1TB/MontereyMigrationWork and
both apps are under /Volumes/external1TB/Applications; on the
legacy route downloads are in ~/MontereyMigrationWork and both
apps are in /Applications on Catalina. The Monterey volume holds
no staging files on either route. AC power
connected. External drive and USB installer both connected. Budget
two to four hours, mostly unattended install time on a USB hard disk
with 4 GB RAM. Any screen that does not match its expected result
is a stop condition: stop, photograph the screen, report it. Do not
improvise past a stop condition. Rollback at every step: reboot
holding Option and pick Catalina-External or High Sierra.

## C1. Build OpenCore in the OCLP GUI

1. In Catalina, open OpenCore-Patcher.app from its staged
   location: /Volumes/external1TB/Applications/OpenCore-Patcher.app
   on the space-phase route, or /Applications/OpenCore-Patcher.app
   on the legacy route. The exact path is the oclp_app value
   recorded in the state file. Stop if it is not there; do not
   download a substitute.
   Expected: OCLP main window with Build and Install OpenCore,
   Create macOS Installer, Post-Install Root Patch, Settings.
   Stop if: the app will not open, or names a different version
   than 2.5.1. Report the exact message.
2. Open Settings. Expected: target model MacBookAir5,2 detected.
   Stop if: any other model is shown. Do not override the model by
   hand; report it.
3. Leave every other setting at the OCLP default for this model.
   OCLP sets csr-active-config 0x803, SecureBootModel Disabled, and
   the AMFI handling for the HD 4000 patches. Do not hand-edit
   config.plist; a hand edit voids every gate in this package.
4. Click Build and Install OpenCore, then Build OpenCore.
   Expected: build log completes without errors, then an
   Install to disk button appears.
   Stop if: the build errors. Photograph the log tail and report it.

## C2. Install OpenCore to the external disk EFI

5. Click Install to disk. Expected: a disk picker listing whole
   disks with model and size, each with an EFI partition.
6. Choose the external disk recorded by phase B: match the whole
   disk and EFI partition identifier in state.txt, and the size
   class of the 1 TB external drive.
   Stop if: the picker does not show that disk, shows two disks you
   cannot tell apart, or offers only the internal disk. Never
   install OpenCore to the internal disk in this migration; the
   internal High Sierra boot path stays Apple-clean.
7. Confirm the EFI partition choice and enter the admin password.
   Expected: OCLP reports OpenCore installed to the chosen EFI
   partition and offers reboot.
   Stop if: OCLP reports any write error. Do not retry onto a
   different partition.

## C3. Boot through OpenCore into the installer

8. Reboot holding Option. Expected: Apple boot picker showing the
   usual volumes plus an EFI Boot entry (OpenCore) from the
   external disk.
   Stop if: no EFI Boot entry appears. Boot Catalina and report the
   picker contents exactly; do not reinstall OpenCore blindly.
9. Pick EFI Boot. Expected: the OpenCore picker (text or graphical)
   listing Catalina-External, High Sierra, and Install macOS
   Monterey from the USB media.
   Stop if: Install macOS Monterey is absent. That means the USB
   media is not seen; report the picker list.
10. Pick Install macOS Monterey. Expected: Apple logo, progress
    bar, then the macOS Recovery utilities window (Restore, Install
    macOS Monterey, Safari, Disk Utility).
    Stop if: a prohibitory sign, a kernel panic, or a hang over
    15 minutes with no progress. Photograph and report.

## C4. Verify the target volume, then install

11. Open Disk Utility. Expected on the space-phase route: two
    APFS containers on the external disk — the Catalina container
    listing Catalina-External, and the Monterey container listing
    the Monterey volume. Expected on the legacy route: one external
    container listing Catalina-External and Monterey. Either way,
    select Monterey and confirm it is APFS and empty or
    near-empty, and confirm Catalina-External is present in its
    container.
    Stop if: Monterey is absent, more than one Monterey volume is
    listed, or Catalina-External is absent.
    Staging never writes to the Monterey volume, so empty or
    near-empty is the expected state on both routes.
    Stop if: Monterey is not empty or near-empty — if it holds user
    data, an existing system, or anything you did not expect, do not
    install over it and do not delete anything to make it empty;
    quit the installer, boot Catalina-External, and report what the
    volume contains. Reusing or clearing a non-empty Monterey volume
    is a separate owner ruling, never an install-time improvisation.
    Do not erase, partition, or create anything in Disk Utility;
    volume creation was phase S or phase B. Never delete the
    Ubuntu partition, external1TB, or the Catalina container.
    Quit Disk Utility.
12. Choose Install macOS Monterey, Continue, agree to the license.
    Expected: a volume picker.
13. Select the Monterey volume — and only the Monterey volume.
    Stop if: the picker defaults to Catalina-External or any other
    volume and Monterey is not selectable. Never install over
    Catalina; it is the rollback.
14. Confirm and let it install. Expected: progress with time
    estimates that lie; several automatic reboots over one to three
    hours on this hardware. At each reboot the machine should
    return through OpenCore to macOS Installer or Monterey on its
    own. If it lands in the Apple picker instead, hold Option, pick
    EFI Boot, then pick macOS Installer (or Monterey once that
    entry replaces it).
    Stop if: an error dialog names a failure, or the same progress
    value holds for over 60 minutes. Photograph and report; do not
    power-cycle mid-write more than once.

## C5. First boot and root patches

15. Expected: Setup Assistant on Monterey (language, region,
    accessibility, Wi-Fi, account creation). Skip Apple ID sign-in
    during setup; it can be added later. Create the local account.
    Stop if: Setup Assistant loops or the desktop never appears
    after 30 minutes.
16. Expected on the desktop: possibly low resolution or no graphics
    acceleration, and an OCLP prompt offering root patches. That is
    normal before patching, not a failure.
17. Get OpenCore-Patcher.app onto Monterey first — it is not there
    by default, and phase B staged it outside Monterey. In Finder
    on Monterey, open the staged location recorded in the state
    file — the external1TB volume, then its Applications folder,
    on the space-phase route; the Catalina-External volume, then
    its Applications folder, on the legacy route — and copy
    OpenCore-Patcher.app from there into Monterey's Applications
    folder (enter the admin password if Finder asks). That copy is
    the pinned 2.5.1 app phase B installed and version-gated; do
    not download a substitute. Stop if: the recorded staging
    location does not show OpenCore-Patcher.app, or the copied app
    names any version other than 2.5.1 — report it instead of
    fetching another copy. Then open the copied
    OpenCore-Patcher.app from Monterey's Applications folder,
    choose Post-Install Root Patch, then Start Root Patching.
    Enter the admin password.
    Expected: patch log completes, offers reboot.
    Stop if: patching errors or names a missing payload. Photograph
    the log tail and report it; do not run macOS updates to fix it.
18. Reboot. If needed, hold Option, pick EFI Boot, then Monterey.
    Expected: normal resolution, smooth window movement, Wi-Fi and
    sound present.
19. Get MontereyMigration.app onto Monterey the same way — it is
    not there by default. In Finder on Monterey, open the
    Catalina-External volume, then its Applications folder, and
    copy MontereyMigration.app from there into Monterey's
    Applications folder; if it is not in that Applications folder,
    copy it from the folder on Catalina from which it was opened
    for phases A and B (for example Downloads on the Catalina user
    account, reached through the Catalina-External volume in
    Finder). Stop if: neither location shows MontereyMigration.app
    — report it instead of downloading a substitute. Then open the
    copied MontereyMigration.app on Monterey (right-click, then
    Open, if Gatekeeper asks) and choose D at the menu to run
    Phase-D-Verify.command. Expected: PASS lines with WARN lines
    for RAM and SIP, one MANUAL sleep-wake check.
    Stop condition for the migration as a whole: any FAIL line.
    Catalina stays the fallback; report the FAIL lines exactly.

## C6. After a phase D pass

- Default boot stays as it is until a separate ruling: Option-boot
  and pick EFI Boot, then Monterey, each time. Making OpenCore the
  default (blessing the EFI) is a separate decision, not part of
  this package.
- Never accept a macOS update without budgeting the root-patch
  reapply and a full 12 GB download. After any update, repeat
  step 17 and phase D.
- Keep the USB installer media until Monterey has survived one
  week of real use.
- After a phase D pass, the staging work dir and both staged apps
  may be deleted from their recorded staging paths to reclaim
  about 27 GB on external1TB (space-phase route) or on the
  Catalina container (legacy route). Keep them until then; a
  root-patch reapply needs OpenCore-Patcher.app, and the copy in
  Monterey's Applications folder from step 17 is the one to keep.
