# MontereyMigration 0.2.1 — design (remedy build, not published)

Status: **working**. Built 2026-12-20 as a remedy under AGENTS.md
§6 after 0.2.0 STOPped on the rig. Not published; a different
hand verifies, another publishes. Rig sequence not yet run.

## Root cause of 0.2.0

0.2.0 `lib/space.sh` parsed human `diskutil list` output treating
virtual and synthesized records as GPT partitions. It matched
Apple_HFS `external1TB` at index 0 with identifier disk5 — the
CoreStorage logical volume, not a partition — set the external
whole disk to disk5, then searched disk5 for an
Apple_CoreStorage Ubuntu partition and an external Catalina APFS
volume. Neither exists there or anywhere as modeled. Rig STOP
2026-12-20 02:03 at menu A; nothing was changed. The false model
(external Catalina container, external1TB as a plain HFS
partition, a legacy same-container route, an internal High
Sierra disk in this migration) is retracted in full.

## Rig reality (inventory 2026-12-20 02:04 EST)

- Internal physical disk 60.7 GB: EFI; Apple_APFS container
  ceiling 60,456,656,896 B, not allocated 12,734,033,920 B,
  holding Macintosh HD - Data, Preboot, Recovery, VM, and
  Macintosh HD mounted `/`. Catalina 10.15.8 boots internal.
- External physical disk 1.0 TB, on-disk order: EFI;
  Apple_CoreStorage `external1TB` 949.9 GB; Apple_Boot 134.2 MB;
  Apple_CoreStorage `Ubuntu` 49.9 GB; Apple_Boot 134.2 MB.
  No APFS on the external disk.
- Virtual disks: Apple_HFS Ubuntu +49.5 GB, Logical Volume on
  the Ubuntu PV, unlocked encrypted; Apple_HFS external1TB
  +949.5 GB, Logical Volume on the external1TB PV, unlocked
  encrypted. A GoogleUpdater disk image is ignored.
- tmutil on Catalina: destination `external1TB` at
  `/Volumes/external1TB`, ID
  A837391C-5804-4F81-87BA-B876EB296304. An earlier screenshot
  showed destination Ubuntu, latest 2026-12-19 16:27.
  Discrepancy unresolved; the backup gate reports live tmutil
  output and never claims coverage.

Identifiers above are inventory examples. Production code
discovers every identifier at runtime and hardcodes none.

## Layout model and parser

Human text over `-plist`, chosen for Bash 3.2/BSD feasibility,
cross-checked across four sources so no single parse is trusted:

- `diskutil list`: headers classified internal/external ×
  physical/virtual/synthesized; partitions in on-disk order
  (slice numbers are not order on this rig); continuation lines
  carry `Logical Volume on <PV>`, the LV UUID, and
  `Unlocked Encrypted`. A plain HFS partition named external1TB
  does not match the LV identification.
- `diskutil apfs list`: container ceiling/not-allocated,
  physical store, volume names and mount points. Tree-bar `|`
  prefixes are stripped before matching; the real format was
  verified against published output during the build, and the
  first fixture run caught and fixed a field-offset defect here.
- `diskutil coreStorage list`: LVG/PV/LVF/LV UUIDs, Disk fields,
  sizes in `NNN B (x GB)` form, encryption Unlocked, volume
  names. Each stack must be exactly one PV and one LV in its own
  group; LV UUIDs must agree with `diskutil list`.
- `diskutil info` on `/`, the external1TB mount, both PVs, and
  the Ubuntu LV: exact byte sizes, location, filesystem, volume
  UUID. CS sizes must agree within 2 GB. Free space inside
  external1TB is gated on `df`, with info free reported beside.

Exact sequences are required: internal EFI + boot-container
physical store only; external pre-S `EFI CS:external1TB BOOT
CS:Ubuntu BOOT`; post-S either booter order with one APFS
partition between the external1TB and Ubuntu PVs. Monterey
route is classified none / own-container / internal-container /
ambiguous before layout verdicts, so phases A/B before
provisioning STOP plainly with run-S-first after basic gates,
while ambiguous or internal-container states STOP as layout
errors in every phase.

## Resize mechanism decision

Chosen surgery, exact form printed in the dry run:

    diskutil coreStorage resizeStack <LV-UUID> <PV-UUID> <new-LV-bytes>B APFS Monterey 0b

New LV bytes = current external1TB LV bytes − 100,000,000,000.

Evidence: Mojave `diskutil(8)` man page
(https://www.unix.com/man-page/mojave/8/diskutil; mirror
https://ss64.com/mac/diskutil.html). Top-level `resizeVolume`
resizes a journaled HFS+ volume/partition and does not document
shrinking a CoreStorage PV. `coreStorage resizeVolume|resizeLV`
shrinking only frees space inside the LVG. `coreStorage
resizePV` shrinks the PV partition and moves the associated
booter. `coreStorage resizeStack lvUUID|device [pvUUID] size
[triplets]` combines resizePV and resizeLV in the correct
sequence for the whole LVG, adjusts the HFS filesystem, the
partition below the PV, and booter location, and new partitions
may fill the freed gap in partitionDisk triplet manner; the man
page example is `resizeStack LVUUID PVUUID 150g ms-dos BOOTCAMP
0`. Both UUIDs are passed so the exact stack is named.

CatalinaUpgrade test-6 divergence, stated honestly: its
identification (info fields on the mount, df free, size-class
and free-space double-shrink guards, marker, re-verify after
ARM) is reused in substance. Its surgery form was plain
`diskutil resizeVolume "$EXT_ID" "${NEW_SIZE_BYTES}B" APFS
"$TARGET_VOLUME" 0b` with EXT_ID the Device Identifier from
info on the mount — on this rig the LV disk — and its model
treated Part of Whole as the external physical disk, which for
a CoreStorage LV is the LV itself. Current inventory shows
external1TB unshrunk and no APFS on the external disk, so no
test-6 surgery success is claimed beyond identification and
command form. Plain resizeVolume on the LV is not the
documented mechanism for shrinking LV+PV and creating a
partition in the gap, so 0.2.1 uses resizeStack.

Fail-closed either way: fingerprint re-verified immediately
before the single command; no sudo (Catalina precedent;
ownership behavior unproven and named as a limit); read-back
requires LV and PV each shrunk 95–105 GB, Monterey APFS
partition between the PVs with volume present and ≥60 GB free,
Ubuntu exact sizes unchanged, internal signature and boot
ceiling unchanged, booter count/signature accounted, volume
UUID unchanged. Command failure with read-back proving nothing
changed removes the marker and still requires an owner ruling
before re-run; anything else is partial state, marker left, no
retry, no second shrink.

## Command-line-only standard (Justin, 2026-12-20 02:11 EST)

Scripted phases, CLI tools only, no OCLP GUI anywhere. Named
exceptions, exhaustive: phase C installer/Setup Assistant
screens, the optional double-click app launch that opens
Terminal (bash menu route bypasses it), and phase D's physical
sleep/wake lid check plus any audio/JavaDistro launch check
the owner chooses — phase D does not assign those. Menu C/R
print documents in Terminal. Verified from OCLP 2.5.1 primary
source (tag 2.5.1, read via GitHub):

- `opencore_legacy_patcher/support/utilities.py` defines
  `--build`, `--model`, `--disable_sip`, `--disable_smb`,
  `--disk`, `--patch_sys_vol`, `--unpatch_sys_vol`,
  `--auto_patch`, `--gui_patch`.
- `support/arguments.py` `_build_handler`: GenerateDefaults
  for the model, then unconditional override — sip_status is
  False only with `--disable_sip`, secure_status False only
  with `--disable_smb` (True otherwise, "Override Defaults
  detected"). `efi_builder/security.py` writes
  csr-active-config bytes 03080000 only when sip_status is
  False and SecureBootModel Disabled only when secure_status
  is False. Phase B always passes both flags and hard-gates
  the built config.plist on both values before any EFI copy.
  The earlier "builds with defaults" claim was false in
  exactly those two settings and is retracted.
- `sys_patch/sys_patch.py` `start_patch` returns exit 0 on
  every internal failure (no patches required, can_patch
  False, support-package/root mount failure, sanity-check
  failure). Phase E therefore requires positive output
  evidence — "- Installing Patchset:", "- Patching complete",
  "Please reboot the machine for patches to take effect", no
  failure line — before recording PHASE_E_PATCHED.
  `_patch_root_vol` also installs OCLP's auto-patcher
  LaunchAgent; disclosed, GUI prompt after future updates is
  not this package's route. The `--disk` argument is defined
  but unused by the 2.5.1 build handler; no phase relies on it.
- `constants.py`: build output at
  `<cwd>/Build-Folder/OpenCore-Build`; CLI current path is the
  working directory (`application_entry.py`).
- `support/install.py` `install_opencore`: mounts the EFI
  partition as root, removes pre-existing EFI/OC, System,
  boot.efi, copies EFI/OC and System, copies boot.efi when
  present, converts to EFI/BOOT/BOOTx64.efi only when boot_efi
  is set (default False; EFI/BOOT otherwise untouched),
  unmounts. Phase B replicates this with fingerprinting,
  boot-path presence gate (System/Library/CoreServices/
  boot.efi or EFI/BOOT/BOOTx64.efi), bounded move-aside
  instead of deletion (fewer than 4 previous payloads plus
  payload-plus-10 MB free-space gate; EFI/BOOT moved aside
  only when the build contains it), and SHA-256 read-back of
  config.plist, OpenCore.efi, and the boot path.
- `ci_tooling/build_modules/package.py`: the pkg installs the
  app to `Library/Application Support/Dortania/OpenCore-Patcher.app`
  and the SUID helper to `Library/PrivilegedHelperTools/…`
  under the target, with an Applications alias from postinstall.
  `support/subprocess_wrapper.py` runs root operations through
  that helper, so phase E installs the pinned pkg to `/` on
  Monterey before `--patch_sys_vol`. Whether either pinned
  distribution pkg accepts the non-boot staging target
  (external1TB) is rig-unproven; version gates fail closed.
- Analytics: phases B/E attempt
  `DisableCrashAndAnalyticsReporting` before invoking OCLP;
  best-effort only, not proven (preference may not flush
  before OCLP reads the legacy plist; analytics thread starts
  at process entry). No copy claims it is set.
- Backup gate: a Time Machine destination on external1TB or
  Ubuntu shares the external physical disk phase S
  repartitions, so it WARNs and requires OVERRIDE however
  recent; only an off-surgery-disk recent backup passes.

Phase C is boot selection only. A blank USB device is formatted
by phase B itself (`diskutil eraseDisk JHFS+ USBINSTALL GPT
<device>`) after ARM and typed device confirmation; no Disk
Utility step exists. Justin's hands: typed ARM/OVERRIDE/device
confirmation, admin password for sudo, phase C screens, and
the named exceptions above.

## Phases

S space (resizeStack, above). A fetch/verify pinned artifacts
to external1TB staging. B installer media + OCLP CLI build +
EFI install + staged app copy; reuses the Monterey volume,
never addVolume. C boot selection. E root patches by CLI on
Monterey (`installer -target /`, then `--patch_sys_vol`;
already-patched Metal state exits resolved; SIP fully enabled
STOPs as not-booted-through-OpenCore). D read-only verification.

Gate order A/B: basic gates, inventory print, then plain
run-S-first when Monterey count is 0; full layout verification,
60 GB floor on the Monterey container, external1TB staging
budget, and backup gate after provisioning. Staging budget:
downloads missing + 13,000,000,000 installer app +
1,500,000,000 OCLP app + 5,000,000,000 margin
(32,647,310,146 B phase A empty; 19,500,000,000 B phase B).

## Pins and permanent flags (unchanged)

OCLP 2.5.1 pkg SHA-256
e4b65f633f97818b26135ba19e528e59dd100a986cf11bdcde62ef51f1e1603a;
InstallAssistant Monterey 12.7.6 build 21H1320 SHA-1
c6c739887291bb4ac38f62e98a783ea078c7a529. Monterey unsupported
by Apple on MacBookAir5,2; HD 4000 root patches required; SIP
lowered permanently on the Monterey volume (csr-active-config
bytes 03080000 via `--disable_sip`, SecureBootModel Disabled
via `--disable_smb`, both gated in the built config); root
patches wiped by updates, reapply phase E; no delta updates;
Monterey security frozen 2024-07-29; 4 GB RAM limits;
external1TB does not grow back.

## Known limits, not proven

- APFS triplet in resizeStack on this encrypted stack:
  documented form, rig-unproven. Read-back fails closed.
- resizeStack ownership/sudo behavior unproven.
- OCLP `--build` on Catalina producing the Monterey config,
  createinstallmedia, installer target selection, and
  `--patch_sys_vol` on this rig: all rig-unproven until run.
- Distribution pkgs to a non-boot target (phase B staging on
  external1TB): rig-unproven, fail-closed version gates.
- OCLP auto-patcher LaunchAgent installed by phase E can
  prompt in a GUI after future updates; disclosed, not used.
- Analytics opt-out best-effort, not proven.
- external1TB free space at run time is a live gate (≥150 GB);
  the fixture assumes the 2026-12-19 readout class.
- tmutil destination discrepancy unresolved by design; a
  destination on the surgery disk never passes without
  OVERRIDE.
