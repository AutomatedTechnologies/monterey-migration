#!/bin/bash
# Phase-B-Installer-Media.command — installer media + Monterey volume.
# Dry run first. Phase B runs only after phase S provisioned the
# Monterey container; before that it STOPs plainly directing the
# owner to phase S first. After ARM (and a second typed
# confirmation naming the exact installer partition), this phase:
#   1. re-verifies both phase A artifacts (pins + signatures),
#   2. installs the pinned InstallAssistant.pkg over any pre-existing
#      app at the staging installer-app path, and verifies its
#      identity (exact name, pinned app version for Monterey 12.7.6
#      build 21H1320, createinstallmedia present, Apple anchor),
#   3. installs the pinned OpenCore-Patcher.pkg over any pre-existing
#      app at the staging OpenCore-Patcher.app path, verifies its
#      version is exactly 2.5.1, builds OpenCore with the OCLP
#      command line (--build --model MacBookAir5,2 --disable_sip
#      --disable_smb; both flags are required, see the build block
#      below; no OCLP GUI anywhere in this package), gates the
#      built config.plist semantics and boot path, and installs
#      the built EFI
#      payload onto the external physical disk EFI partition from
#      the verified layout inventory (mount, copy, hash read-back,
#      unmount — the same transfer OCLP install.py performs),
# Staging is gated before ARM (mm_staging_plan) and always on
# external1TB: both apps under /Volumes/external1TB/Applications
# with installer -target /Volumes/external1TB, never on the
# internal Catalina container with its about 12.7 GB not allocated
# and never on the Monterey volume.
#   4. creates the installer-media partition on the external
#      1 TB disk already in play — no removable device is
#      required, asked for, or accepted. The Monterey APFS
#      container (100 GB class, target volume empty) is shrunk
#      by 20 GB with diskutil apfs resizeContainer, adding one
#      JHFS+ partition named MontereyInstaller immediately after
#      the container partition. createinstallmedia rejects APFS
#      volumes ("APFS disks may not be used as bootable install
#      media"), so the media partition is JHFS+, never an APFS
#      volume inside the target container. A partition left by a
#      prior phase B run (MontereyInstaller, or Install macOS
#      Monterey after media creation) is reused and re-erased by
#      createinstallmedia only after identity checks; no other
#      volume is ever auto-picked.
#   5. re-verifies the installer partition fingerprint
#      immediately before createinstallmedia erases that
#      partition — and only that partition — then read-back
#      verifies the renamed Install macOS Monterey volume and
#      its bootable content.
#   6. verifies and reuses the Monterey APFS volume phase S
#      provisioned in its own external container. The target
#      volume is never erased, never given to createinstallmedia,
#      and must still have at least 60 GB free in its container
#      after the 20 GB carve, or phase B STOPs with the numbers.
# It never erases a whole disk and never touches the internal
# disk, the external1TB stack, the Ubuntu stack, or either
# booter. Its only external1TB writes are the two staged apps
# under external1TB/Applications, the OpenCore build folder, and
# a copy of MontereyMigration.app for phases E and D.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
. "$RES/lib/common.sh"
mm_init B
mm_gates_ab

OCLP_PKG="$WORK_DIR/OpenCore-Patcher.pkg"
INSTALLER_PKG="$WORK_DIR/InstallAssistant.pkg"

# --- Installer partition plan (dry run, pre-ARM) ---
# Exactly two states are accepted: no installer partition yet
# (phase B carves one after ARM), or exactly one recognized
# installer partition from a prior run (reused). Anything else
# STOPs here, before ARM.
INST_PLAN=""
INST_CONFIRM_NAME=""
NEW_CEILING_GB=0
verify_installer_partition() { # $1 partition id; sets INST_FP or STOPs
  _ii=$(diskutil info "$1" 2>/dev/null) || mm_fail "diskutil cannot read installer partition $1. Refusing to aim the erase at an unreadable partition. Nothing was changed."
  _iid=$(info_field "$_ii" "Device Identifier")
  _iwhole=$(info_field "$_ii" "Part of Whole")
  _iloc=$(info_field "$_ii" "Device Location")
  _iname=$(info_field "$_ii" "Volume Name")
  _ifs=$(info_field "$_ii" "File System Personality")
  _isize=$(mm_bytes_in "$(info_field "$_ii" "Disk Size")")
  case "$_isize" in ''|*[!0-9]*) _isize=0 ;; esac
  _imount=$(info_field "$_ii" "Mount Point")
  echo "Installer partition fingerprint: id=${_iid:-unknown} name='${_iname:-unknown}' whole=${_iwhole:-unknown} location=${_iloc:-unknown} filesystem='${_ifs:-unknown}' size=$(mm_gb_of "$_isize") GB ($_isize bytes) mount='${_imount:-none}'"
  [ "$_iid" = "$1" ] || mm_fail "Installer partition reports Device Identifier '${_iid:-unknown}', not $1 from the layout inventory. Refusing. Nothing was changed."
  [ "$_iid" != "$MON_VOLUME_ID" ] || mm_fail "Installer partition $1 is the Monterey target volume $MON_VOLUME_ID. Refusing: createinstallmedia never touches the target volume. Nothing was changed."
  [ "$_iid" != "$MON_PHYS_ID" ] && [ "$_iid" != "$EXT_EFI_ID" ] && \
  [ "$_iid" != "$EXT_PV_ID" ] && [ "$_iid" != "$UBUNTU_PV_ID" ] && \
  [ "$_iid" != "$EXT_LV_ID" ] && [ "$_iid" != "$UBUNTU_LV_ID" ] || \
    mm_fail "Installer partition $1 collides with a protected identifier (Monterey container store $MON_PHYS_ID, EFI $EXT_EFI_ID, external1TB PV $EXT_PV_ID, Ubuntu PV $UBUNTU_PV_ID, logical volumes $EXT_LV_ID/$UBUNTU_LV_ID). Refusing. Nothing was changed."
  [ "$_iwhole" = "$EXT_WHOLE" ] || mm_fail "Installer partition $1 reports Part of Whole '${_iwhole:-unknown}', not the external 1 TB disk $EXT_WHOLE. Refusing to erase a partition on another disk. Nothing was changed."
  [ "$_iloc" = "External" ] || mm_fail "Installer partition $1 reports Device Location '${_iloc:-unknown}', not External. Refusing. Nothing was changed."
  case "$_iname" in
    "$INSTALLER_PART_NAME"|"$INSTALLER_MEDIA_NAME") : ;;
    *) mm_fail "Installer partition $1 is named '${_iname:-unknown}', not '$INSTALLER_PART_NAME' or '$INSTALLER_MEDIA_NAME'. Refusing to erase a partition this package did not create. Nothing was changed." ;;
  esac
  [ "$_ifs" = "Journaled HFS+" ] || mm_fail "Installer partition $1 filesystem is '${_ifs:-unknown}', not Journaled HFS+. createinstallmedia requires a JHFS+ media partition and rejects APFS volumes. Refusing. Nothing was changed."
  _igb=$(mm_gb_of "$_isize")
  [ "$_igb" -ge 16 ] && [ "$_igb" -le 24 ] || mm_fail "Installer partition $1 is ${_igb} GB ($_isize bytes), outside the 16-24 GB class of this package's ${INSTALLER_PART_GB} GB media partition. Refusing to erase it. Nothing was changed."
  INST_FP="$_iid|$_iname|$_isize|$_iwhole|$_ifs"
  INST_MOUNT="$_imount"
  INST_NAME_SEEN="$_iname"
}
if [ "$INST_COUNT" = 0 ]; then
  _ceil_gb=$(mm_gb_of "$MON_CEILING_BYTES")
  NEW_CEILING_GB=$(( _ceil_gb - INSTALLER_PART_GB ))
  _free_after=$(( MON_FREE_BYTES - INSTALLER_PART_GB * 1000000000 ))
  echo "Installer partition plan: none exists yet. After ARM, phase B will shrink the Monterey container $MON_CONTAINER (physical store $MON_PHYS_ID, ${_ceil_gb} GB ceiling, $(mm_gb_of "$MON_FREE_BYTES") GB free) to ${NEW_CEILING_GB} GB and add one ${INSTALLER_PART_GB} GB JHFS+ partition named $INSTALLER_PART_NAME immediately after it, on external disk $EXT_WHOLE. Exact command: sudo diskutil apfs resizeContainer $MON_PHYS_ID ${NEW_CEILING_GB}g JHFS+ $INSTALLER_PART_NAME 0"
  [ "$_ceil_gb" -ge 95 ] && [ "$_ceil_gb" -le 105 ] || mm_fail "Monterey container ceiling is ${_ceil_gb} GB ($MON_CEILING_BYTES bytes), outside the recorded 100 GB class, and no installer partition exists. Refusing to shrink an unexpected container; report the layout lines above exactly. Nothing was changed."
  [ "$_free_after" -ge $(( MIN_FREE_GB * 1000000000 )) ] || mm_fail "Carving the ${INSTALLER_PART_GB} GB installer partition would leave $(mm_gb_of "$_free_after") GB free in the Monterey container, below the ${MIN_FREE_GB} GB floor (container free now $(mm_gb_of "$MON_FREE_BYTES") GB, $MON_FREE_BYTES bytes). STOP with numbers; freeing space is an owner ruling. Nothing was changed."
  echo "Gate installer-partition: PLAN (carve ${INSTALLER_PART_GB} GB JHFS+ $INSTALLER_PART_NAME from container $MON_CONTAINER; Monterey target keeps $(mm_gb_of "$_free_after") GB free against the ${MIN_FREE_GB} GB floor; no removable device is used)"
  INST_PLAN="carve"
  INST_CONFIRM_NAME="$INSTALLER_PART_NAME"
elif [ "$INST_COUNT" = 1 ]; then
  verify_installer_partition "$INST_PART_ID"
  echo "Gate installer-partition: PASS (prior-run partition $INST_PART_ID named '$INST_NAME_SEEN' on $EXT_WHOLE will be reused and re-erased by createinstallmedia only; Monterey container $MON_CONTAINER keeps $(mm_gb_of "$MON_FREE_BYTES") GB free against the ${MIN_FREE_GB} GB floor)"
  INST_PLAN="reuse"
  INST_CONFIRM_NAME="$INST_NAME_SEEN"
  INST_FP_SAVED="$INST_FP"
else
  mm_fail "Found $INST_COUNT installer partitions on $EXT_WHOLE, expected at most 1. Ambiguous erase target — refusing to pick one. Nothing was changed."
fi

# Target volume check, before ARM. The space gate already proved
# exactly one Monterey volume in its own external container in the
# recorded position; verify it once more by diskutil info and
# reuse it. Phase B never adds a volume.
_minfo=$(diskutil info "$MON_VOLUME_ID" 2>/dev/null) || mm_fail "Monterey volume $MON_VOLUME_ID is in the layout but diskutil cannot read it. Refusing to use it. Nothing was changed."
_mcontainer=$(info_field "$_minfo" "APFS Container")
[ "$_mcontainer" = "$MON_CONTAINER" ] || mm_fail "Monterey volume $MON_VOLUME_ID reports APFS Container ${_mcontainer:-unknown}, not $MON_CONTAINER from the layout inventory. Ambiguous — refusing. Nothing was changed."
VOLUME_CONTAINER="$MON_CONTAINER"; VOLUME_ID="$MON_VOLUME_ID"
echo "Gate target-volume: PASS (Monterey volume $VOLUME_ID provisioned by phase S in its own external container $VOLUME_CONTAINER, physical store $MON_PHYS_ID on $EXT_WHOLE; phase B reuses it, never erases it, and never gives it to createinstallmedia)"

echo "OpenCore will be built by the OCLP command line and installed to EFI partition $EXT_EFI_ID on external physical disk $EXT_WHOLE; no OCLP GUI step exists."
echo "Phase A artifacts expected in $WORK_DIR on $STAGING_ROUTE (presence and pinned size checked now in the dry run; hash and signature re-verified after ARM, before any write)."
[ -f "$OCLP_PKG" ] && [ ! -L "$OCLP_PKG" ] && [ "$(file_size "$OCLP_PKG")" = "$OCLP_SIZE" ] || mm_fail "OpenCore-Patcher.pkg is missing, symlinked, or not the pinned $OCLP_SIZE bytes at $OCLP_PKG. Run phase A first. Nothing was changed."
[ -f "$INSTALLER_PKG" ] && [ ! -L "$INSTALLER_PKG" ] && [ "$(file_size "$INSTALLER_PKG")" = "$INSTALLER_SIZE" ] || mm_fail "InstallAssistant.pkg is missing, symlinked, or not the pinned $INSTALLER_SIZE bytes at $INSTALLER_PKG. Run phase A first. Nothing was changed."
echo "Gate artifacts-present: PASS (both pinned packages present at exact size in $WORK_DIR)"
echo "Installer app will be staged at $INSTALLER_APP (installer -target $INSTALL_TARGET); OpenCore-Patcher.app at $OCLP_APP."
VOLUME_PLAN="reuse the existing Monterey volume $VOLUME_ID in container $VOLUME_CONTAINER (target volume never erased)"
if [ "$INST_PLAN" = "carve" ]; then
  MEDIA_PLAN="shrink Monterey container $MON_CONTAINER (physical store $MON_PHYS_ID) to ${NEW_CEILING_GB} GB, adding one ${INSTALLER_PART_GB} GB JHFS+ partition named $INSTALLER_PART_NAME on external disk $EXT_WHOLE, then ERASE that partition only as Monterey installer media"
else
  MEDIA_PLAN="ERASE the existing installer partition $INST_PART_ID named '$INST_CONFIRM_NAME' on external disk $EXT_WHOLE only, as Monterey installer media"
fi
if ! mm_arm "install the Monterey installer app to $INSTALLER_APP and OpenCore-Patcher.app to $OCLP_APP (staging route $STAGING_ROUTE), build OpenCore by command line for $EXPECTED_MODEL and install it to EFI partition $EXT_EFI_ID on external physical disk $EXT_WHOLE, $MEDIA_PLAN, and $VOLUME_PLAN. No removable device is used. The internal disk, external1TB stack, Ubuntu stack, and booters are not touched; external1TB writes are the staged apps, the OpenCore build folder, and a copy of MontereyMigration.app for phases E and D."; then
  exit 0
fi
printf "Second confirmation: type the exact installer partition name %s to authorize erasing that partition only: " "$INST_CONFIRM_NAME"
IFS= read -r _confirm || _confirm=""
[ "$_confirm" = "$INST_CONFIRM_NAME" ] || mm_fail "Installer partition confirmation did not match '$INST_CONFIRM_NAME'. Nothing was changed."

# --- Ensure staging work dir (route probed in dry run) ---
mm_ensure_work_dir

# --- Re-verify artifacts before any write ---
mm_verify_pin "$OCLP_PKG" "$OCLP_SIZE" 256 "$OCLP_SHA256" "OpenCore-Patcher.pkg"
mm_verify_oclp_signature "$OCLP_PKG"
mm_verify_pin "$INSTALLER_PKG" "$INSTALLER_SIZE" 1 "$INSTALLER_SHA1" "InstallAssistant.pkg"
mm_verify_installer_signature "$INSTALLER_PKG"

# --- Install the Monterey installer app ---
# Always install the pinned package, over any pre-existing app: a
# pre-existing installer app never skips the pinned install, and its
# version is gated below before any media is created.
if [ -d "$INSTALLER_APP" ]; then
  echo "Pre-existing $INSTALLER_APP found; installing the pinned InstallAssistant.pkg over it (a pre-existing app never bypasses the pin)."
fi
mm_recheck_staging_targets
echo "Installing pinned InstallAssistant.pkg to $INSTALL_TARGET (admin password prompt is expected) ..."
sudo installer -pkg "$INSTALLER_PKG" -target "$INSTALL_TARGET" || mm_fail "InstallAssistant.pkg installation failed. No volume or media change was made."
[ -d "$INSTALLER_APP" ] || mm_fail "Installer app not present at $INSTALLER_APP after package install. STOP."
case "$INSTALLER_APP" in
  *"/Install macOS Monterey.app") : ;;
  *) mm_fail "Installer app path '$INSTALLER_APP' is not 'Install macOS Monterey.app'. Refusing any other installer." ;;
esac
# Installer app version gate: the Install macOS Monterey.app bundle
# version for Monterey $TARGET_OS (build $TARGET_BUILD) is
# $INSTALLER_APP_VERSION (Apple versions the installer app itself in
# the 17.x series, not 12.x). Accept that exact bundle version, or an
# exact $TARGET_OS string; anything else, or an unreadable version,
# STOPs before media creation.
INSTALLER_APP_VER=$(app_short_version "$INSTALLER_APP")
case "$INSTALLER_APP_VER" in
  "$INSTALLER_APP_VERSION"|"$TARGET_OS") : ;;
  *) mm_fail "Installer app version is '${INSTALLER_APP_VER:-unreadable}', not the pinned Monterey $TARGET_OS (build $TARGET_BUILD) installer app version $INSTALLER_APP_VERSION. STOP — refusing to build media from an unpinned installer. No media was created." ;;
esac
CREATEINSTALLMEDIA="$INSTALLER_APP/Contents/Resources/createinstallmedia"
[ -x "$CREATEINSTALLMEDIA" ] || mm_fail "createinstallmedia is missing or not executable inside $INSTALLER_APP. STOP."
echo "Verifying installer app identity (Apple anchor) ..."
codesign --verify --deep --strict -R="anchor apple" "$INSTALLER_APP" || mm_fail "Installer app codesign verification against the Apple anchor FAILED. STOP — refusing to build media from it."
echo "Gate installer-app: PASS ($INSTALLER_APP, version $INSTALLER_APP_VER = Monterey $TARGET_OS build $TARGET_BUILD, Apple anchor verified)"

# --- Install OpenCore Patcher app (command line only) ---
# Always install the pinned package, over any pre-existing app, then
# gate the app version exactly; existence alone never passes.
if [ -d "$OCLP_APP" ]; then
  echo "Pre-existing $OCLP_APP found; installing the pinned OpenCore-Patcher.pkg over it (a pre-existing app never bypasses the pin)."
fi
mm_recheck_staging_targets
echo "Installing pinned OpenCore-Patcher.pkg to $INSTALL_TARGET (admin password prompt is expected) ..."
sudo installer -pkg "$OCLP_PKG" -target "$INSTALL_TARGET" || mm_fail "OpenCore-Patcher.pkg installation failed. Installer media was not created."
[ -d "$OCLP_APP" ] || mm_fail "OpenCore-Patcher.app not present at $OCLP_APP after package install. STOP."
OCLP_APP_VER=$(app_short_version "$OCLP_APP")
[ "$OCLP_APP_VER" = "$OCLP_VERSION" ] || mm_fail "OpenCore-Patcher.app version is '${OCLP_APP_VER:-unreadable}', not the pinned $OCLP_VERSION. STOP — refusing to proceed with an unpinned OCLP app. No media was created."
echo "Gate OCLP-app: PASS ($OCLP_APP, version $OCLP_APP_VER; OpenCore build and EFI install follow here by command line)"


# --- Build OpenCore by command line, install to external EFI ---
# OCLP 2.5.1 CLI evidence (source at tag 2.5.1):
# support/utilities.py defines --build/--model/--disable_sip/
# --disable_smb/--patch_sys_vol. support/arguments.py
# _build_handler first runs GenerateDefaults for the model, then
# UNCONDITIONALLY overrides: sip_status is False only when
# --disable_sip is passed (True otherwise) and secure_status is
# False only when --disable_smb is passed (True otherwise).
# efi_builder/security.py writes csr-active-config bytes
# 03080000 only when sip_status is False and SecureBootModel
# "Disabled" only when secure_status is False. Omitting either
# flag therefore re-enables SIP/SecureBootModel for this model
# and root patching cannot hold, so both flags are always
# passed and the built config.plist is gated on the exact
# values below before any EFI copy. constants.py puts output at
# <cwd>/Build-Folder/OpenCore-Build; support/install.py
# install_opencore mounts the EFI partition, removes EFI/OC,
# System, and boot.efi, copies EFI/OC and System, copies
# boot.efi when present, and converts to EFI/BOOT/BOOTx64.efi
# only when boot_efi is set (default False; EFI/BOOT is
# otherwise left untouched). The --disk argument exists but is
# unused by the 2.5.1 build handler, so the EFI transfer is
# done here, fingerprinted and read back, instead of through
# any GUI picker. Deviations from install.py, disclosed: phase
# B moves pre-existing payloads aside instead of deleting them
# (bounded, see the move-aside gate below), and moves a
# pre-existing EFI/BOOT aside only when the build itself
# contains EFI/BOOT; otherwise EFI/BOOT is left untouched,
# matching install.py with boot_efi False.
OCLP_BIN="$OCLP_APP/Contents/MacOS/OpenCore-Patcher"
[ -x "$OCLP_BIN" ] || mm_fail "OCLP command-line binary is missing or not executable at $OCLP_BIN. STOP — no GUI fallback exists in this package. Installer media was not created."
EFI_ID="$EXT_EFI_ID"; EFI_WHOLE="$EXT_WHOLE"
[ -n "$EFI_ID" ] || mm_fail "Layout inventory recorded no EFI partition on external physical disk $EFI_WHOLE. STOP: OpenCore has no verified EFI target. Installer media was not created; report this exactly."
_efiinfo=$(diskutil info "$EFI_ID" 2>/dev/null) || mm_fail "diskutil cannot read EFI partition $EFI_ID. Refusing to write OpenCore to an unreadable partition. Installer media was not created."
_efiwhole=$(info_field "$_efiinfo" "Part of Whole")
_efilocation=$(info_field "$_efiinfo" "Device Location")
[ "$_efiwhole" = "$EFI_WHOLE" ] || mm_fail "EFI partition $EFI_ID reports Part of Whole '${_efiwhole:-unknown}', not external physical disk $EFI_WHOLE. Refusing. Installer media was not created."
[ "$_efilocation" = "External" ] || mm_fail "EFI partition $EFI_ID reports Device Location '${_efilocation:-unknown}', not External. Refusing. Installer media was not created."
echo "Gate EFI-target: PASS ($EFI_ID on external physical disk $EFI_WHOLE)"
# Analytics opt-out is best-effort only, not proven: this
# defaults write may not have flushed to the legacy plist file
# OCLP reads before the binary starts, and OCLP starts its
# analytics thread at process entry. No copy in this package
# claims the opt-out is set.
defaults write com.dortania.opencore-legacy-patcher DisableCrashAndAnalyticsReporting -bool true 2>/dev/null || true
echo "Building OpenCore by command line: $OCLP_BIN --build --model $EXPECTED_MODEL --disable_sip --disable_smb (working dir $WORK_DIR) ..."
( cd "$WORK_DIR" && "$OCLP_BIN" --build --model "$EXPECTED_MODEL" --disable_sip --disable_smb ) || mm_fail "OCLP command-line build failed. No EFI write was made and installer media was not created. Report the build output above exactly; no GUI fallback exists."
OC_BUILD="$WORK_DIR/Build-Folder/OpenCore-Build"
[ -f "$OC_BUILD/EFI/OC/config.plist" ] || mm_fail "OpenCore build output missing EFI/OC/config.plist under $OC_BUILD. STOP — refusing to install an incomplete build. No EFI write was made."
[ -f "$OC_BUILD/EFI/OC/OpenCore.efi" ] || mm_fail "OpenCore build output missing EFI/OC/OpenCore.efi under $OC_BUILD. STOP — refusing to install an incomplete build. No EFI write was made."
# Boot path gate: the firmware-visible entry comes from
# System/Library/CoreServices/boot.efi (or EFI/BOOT/BOOTx64.efi),
# not from EFI/OC alone. Require at least one in the build
# output before any EFI copy, and hash-read it back below.
BOOT_SRC=""; BOOT_DST_REL=""
if [ -f "$OC_BUILD/System/Library/CoreServices/boot.efi" ]; then
  BOOT_SRC="$OC_BUILD/System/Library/CoreServices/boot.efi"
  BOOT_DST_REL="System/Library/CoreServices/boot.efi"
elif [ -f "$OC_BUILD/EFI/BOOT/BOOTx64.efi" ]; then
  BOOT_SRC="$OC_BUILD/EFI/BOOT/BOOTx64.efi"
  BOOT_DST_REL="EFI/BOOT/BOOTx64.efi"
else
  mm_fail "OpenCore build output has no boot path: neither System/Library/CoreServices/boot.efi nor EFI/BOOT/BOOTx64.efi under $OC_BUILD. STOP — refusing to install an EFI payload the firmware cannot boot. No EFI write was made and installer media was not created."
fi
echo "Gate OpenCore-build: PASS ($OC_BUILD/EFI/OC/config.plist, OpenCore.efi, and boot path $BOOT_DST_REL present)"
# Config semantics gate, hard, before any EFI copy: the built
# config.plist must carry SecureBootModel Disabled and
# csr-active-config bytes 03080000 (0x803, SIP lowered for root
# patching). Anything else — including an unreadable config —
# STOPs here; there is no ungated print and no fallback.
_cfg_xml=$(plutil -convert xml1 -o - "$OC_BUILD/EFI/OC/config.plist" 2>/dev/null) || mm_fail "Built config.plist cannot be read by plutil. STOP — refusing to install an unverified OpenCore configuration. No EFI write was made."
_cfg_vals=$(printf '%s\n' "$_cfg_xml" | awk '
  /<key>SecureBootModel<\/key>/ {
    if ($0 ~ /<string>/) { v = $0; sub(/.*<string>/, "", v); sub(/<\/string>.*/, "", v); sbm = v }
    else want = "sbm"
    next }
  /<key>csr-active-config<\/key>/ {
    if ($0 ~ /<data>/) {
      v = $0; sub(/.*<data>/, "", v)
      if (v ~ /<\/data>/) { sub(/<\/data>.*/, "", v); csr = v }
      else { csr = v; want = "csr"; indata = 1 }
    } else want = "csr"
    next }
  want == "sbm" && /<string>/ {
    v = $0; sub(/.*<string>/, "", v); sub(/<\/string>.*/, "", v)
    sbm = v; want = ""; next }
  want == "csr" {
    line = $0
    if (line ~ /<data>/) { indata = 1; sub(/.*<data>/, "", line) }
    if (indata) {
      if (line ~ /<\/data>/) { sub(/<\/data>.*/, "", line); csr = csr line; want = ""; indata = 0 }
      else csr = csr line
    }
    next }
  END { gsub(/[[:space:]]/, "", csr); print sbm "|" csr }')
_cfg_sbm=${_cfg_vals%%|*}; _cfg_csr_b64=${_cfg_vals##*|}
# Base64 AwgAAA== is exactly the four bytes 03 08 00 00.
[ "$_cfg_sbm" = "Disabled" ] || mm_fail "Built config.plist SecureBootModel is '${_cfg_sbm:-unreadable}', not Disabled. STOP — the OCLP build did not lower SecureBootModel (the --disable_smb flag is required in OCLP 2.5.1); refusing to install it. No EFI write was made and installer media was not created. Report this exactly; do not boot from any earlier EFI copy expecting root patches to hold."
[ "$_cfg_csr_b64" = "AwgAAA==" ] || mm_fail "Built config.plist csr-active-config is not bytes 03080000 (base64 '${_cfg_csr_b64:-unreadable}', expected AwgAAA==). STOP — the OCLP build did not lower SIP for root patching (the --disable_sip flag is required in OCLP 2.5.1); refusing to install it. No EFI write was made and installer media was not created. Report this exactly."
echo "Gate config-semantics: PASS (SecureBootModel Disabled, csr-active-config bytes 03080000 in the built config.plist, verified before any EFI copy)"
echo "Mounting EFI partition $EFI_ID (admin password prompt is expected) ..."
sudo diskutil mount "$EFI_ID" || mm_fail "Mounting EFI partition $EFI_ID failed. No EFI write was made and installer media was not created."
_efiinfo=$(diskutil info "$EFI_ID" 2>/dev/null) || mm_fail "diskutil cannot read EFI partition $EFI_ID after mount. STOP."
EFI_MOUNT=$(info_field "$_efiinfo" "Mount Point")
case "$EFI_MOUNT" in
  "$VOLUMES_DIR"/*|/Volumes/*) : ;;
  *) mm_fail "EFI partition $EFI_ID mounted at '${EFI_MOUNT:-unknown}', not under $VOLUMES_DIR. Refusing to write. Unmount it and report this exactly." ;;
esac
[ -d "$EFI_MOUNT" ] && [ ! -L "$EFI_MOUNT" ] || mm_fail "EFI mount point $EFI_MOUNT is not a real directory (or is a symlink). Refusing sudo writes through it."
echo "EFI partition $EFI_ID mounted at $EFI_MOUNT; current contents:"
ls -la "$EFI_MOUNT" || true
# Move-aside accumulation bound: this package moves pre-existing
# payloads aside instead of deleting them (install.py deletes).
# On the 209.7 MB EFI partition, unbounded OC-previous-* /
# System-previous-* / BOOT-previous-* / boot-previous-*.efi
# copies across re-runs can fill the partition mid-copy. Bound
# it before any move or copy: at 4 or more previous payloads,
# STOP for owner-ruled command-line cleanup; also require free
# space for the whole build payload plus a 10 MB margin, since
# moving aside frees nothing.
_prev_count=0
for _prev in "$EFI_MOUNT"/EFI/OC-previous-* "$EFI_MOUNT"/System-previous-* \
             "$EFI_MOUNT"/EFI/BOOT-previous-* "$EFI_MOUNT"/boot-previous-*.efi; do
  [ -e "$_prev" ] && _prev_count=$(( _prev_count + 1 ))
done
echo "Gate EFI-move-aside: $_prev_count previous payload(s) already on $EFI_MOUNT (bound: fewer than 4)"
[ "$_prev_count" -lt 4 ] || mm_fail "EFI partition $EFI_ID already holds $_prev_count moved-aside previous payloads (OC-previous-*, System-previous-*, BOOT-previous-*, boot-previous-*.efi). STOP before any EFI write: re-running would accumulate more on the 209.7 MB partition and can fill it mid-copy. Cleanup is an owner-ruled command-line act (mount $EFI_ID, list and remove only the *-previous-* payloads no longer needed, unmount), then re-run phase B. Nothing was copied and installer media was not created."
_payload_kb=0
for _part in "$OC_BUILD/EFI/OC" "$OC_BUILD/System" "$OC_BUILD/EFI/BOOT"; do
  if [ -d "$_part" ]; then
    _kb=$(du -sk "$_part" 2>/dev/null | awk '{print $1}')
    case "$_kb" in ''|*[!0-9]*) _kb=0 ;; esac
    _payload_kb=$(( _payload_kb + _kb ))
  fi
done
[ -f "$OC_BUILD/boot.efi" ] && _payload_kb=$(( _payload_kb + 1024 ))
_efi_free_kb=$(df -k "$EFI_MOUNT" 2>/dev/null | awk 'NR == 2 {print $4}')
case "$_efi_free_kb" in ''|*[!0-9]*)
  mm_fail "Cannot read free space on EFI mount $EFI_MOUNT. STOP before any EFI write; installer media was not created." ;;
esac
echo "Gate EFI-space: payload about ${_payload_kb} KB, free ${_efi_free_kb} KB on $EFI_MOUNT (10 MB margin required; moving aside frees nothing)"
[ "$_efi_free_kb" -ge $(( _payload_kb + 10240 )) ] || mm_fail "EFI partition $EFI_ID has ${_efi_free_kb} KB free, less than the build payload (about ${_payload_kb} KB) plus a 10 MB margin. STOP before any EFI write: moved-aside previous payloads are the usual cause; cleanup is an owner-ruled command-line act. Nothing was copied and installer media was not created."
if [ -e "$EFI_MOUNT/EFI/OC" ]; then
  _oc_backup="$EFI_MOUNT/EFI/OC-previous-$(date +%Y%m%d%H%M%S)"
  echo "Pre-existing EFI/OC found; moving it to $_oc_backup (never deleted by this package)."
  sudo mv "$EFI_MOUNT/EFI/OC" "$_oc_backup" || mm_fail "Cannot move pre-existing EFI/OC aside. STOP — nothing copied."
fi
sudo mkdir -p "$EFI_MOUNT/EFI" || mm_fail "Cannot create EFI folder on $EFI_MOUNT. STOP."
sudo cp -R "$OC_BUILD/EFI/OC" "$EFI_MOUNT/EFI/OC" || mm_fail "Copying EFI/OC to $EFI_MOUNT failed. STOP — partial EFI state; report exactly, do not boot from it."
if [ -e "$EFI_MOUNT/System" ]; then
  _sys_backup="$EFI_MOUNT/System-previous-$(date +%Y%m%d%H%M%S)"
  echo "Pre-existing System folder found; moving it to $_sys_backup."
  sudo mv "$EFI_MOUNT/System" "$_sys_backup" || mm_fail "Cannot move pre-existing System folder aside. STOP."
fi
if [ -d "$OC_BUILD/System" ]; then
  sudo cp -R "$OC_BUILD/System" "$EFI_MOUNT/System" || mm_fail "Copying System folder to $EFI_MOUNT failed. STOP — partial EFI state; report exactly."
fi
if [ -e "$EFI_MOUNT/boot.efi" ]; then
  sudo mv "$EFI_MOUNT/boot.efi" "$EFI_MOUNT/boot-previous-$(date +%Y%m%d%H%M%S).efi" || mm_fail "Cannot move pre-existing boot.efi aside. STOP."
fi
if [ -f "$OC_BUILD/boot.efi" ]; then
  sudo cp "$OC_BUILD/boot.efi" "$EFI_MOUNT/boot.efi" || mm_fail "Copying boot.efi to $EFI_MOUNT failed. STOP — partial EFI state; report exactly."
fi
if [ -d "$OC_BUILD/EFI/BOOT" ]; then
  if [ -e "$EFI_MOUNT/EFI/BOOT" ]; then
    sudo mv "$EFI_MOUNT/EFI/BOOT" "$EFI_MOUNT/EFI/BOOT-previous-$(date +%Y%m%d%H%M%S)" || mm_fail "Cannot move pre-existing EFI/BOOT aside. STOP."
  fi
  sudo cp -R "$OC_BUILD/EFI/BOOT" "$EFI_MOUNT/EFI/BOOT" || mm_fail "Copying EFI/BOOT to $EFI_MOUNT failed. STOP — partial EFI state; report exactly."
fi
_cfg_src=$(shasum -a 256 "$OC_BUILD/EFI/OC/config.plist" | awk '{print $1}')
_cfg_dst=$(shasum -a 256 "$EFI_MOUNT/EFI/OC/config.plist" 2>/dev/null | awk '{print $1}')
_oc_src=$(shasum -a 256 "$OC_BUILD/EFI/OC/OpenCore.efi" | awk '{print $1}')
_oc_dst=$(shasum -a 256 "$EFI_MOUNT/EFI/OC/OpenCore.efi" 2>/dev/null | awk '{print $1}')
[ -n "$_cfg_dst" ] && [ "$_cfg_src" = "$_cfg_dst" ] || mm_fail "EFI read-back FAILED: config.plist hash on $EFI_MOUNT (${_cfg_dst:-missing}) does not match the build ($_cfg_src). STOP — do not boot from this EFI; report exactly."
[ -n "$_oc_dst" ] && [ "$_oc_src" = "$_oc_dst" ] || mm_fail "EFI read-back FAILED: OpenCore.efi hash on $EFI_MOUNT (${_oc_dst:-missing}) does not match the build ($_oc_src). STOP — do not boot from this EFI; report exactly."
_boot_src_hash=$(shasum -a 256 "$BOOT_SRC" | awk '{print $1}')
_boot_dst_hash=$(shasum -a 256 "$EFI_MOUNT/$BOOT_DST_REL" 2>/dev/null | awk '{print $1}')
[ -n "$_boot_dst_hash" ] && [ "$_boot_src_hash" = "$_boot_dst_hash" ] || mm_fail "EFI read-back FAILED: boot path $BOOT_DST_REL hash on $EFI_MOUNT (${_boot_dst_hash:-missing}) does not match the build ($_boot_src_hash). STOP — do not boot from this EFI; report exactly."
echo "Gate EFI-install: PASS (OpenCore installed to $EFI_ID on $EFI_WHOLE; config.plist SHA-256 $_cfg_dst, OpenCore.efi SHA-256 $_oc_dst, and boot path $BOOT_DST_REL SHA-256 $_boot_dst_hash read back matching the build)"
diskutil umount "$EFI_MOUNT" || echo "WARN: EFI partition $EFI_ID did not unmount cleanly from $EFI_MOUNT; eject it before rebooting."
mm_state "PHASE_B_OPENCORE_INSTALLED efi_partition=$EFI_ID external_whole=$EFI_WHOLE config_sha256=$_cfg_dst opencore_sha256=$_oc_dst boot_path=$BOOT_DST_REL boot_sha256=$_boot_dst_hash build=\"$OC_BUILD\""

# Copy this app into the staging work dir so phases E and D run
# from external1TB after Monterey first boots.
APP_ROOT="$(cd "$RES/../.." && pwd)"
case "$APP_ROOT" in
  */MontereyMigration.app) : ;;
  *) mm_fail "Cannot identify the MontereyMigration.app bundle from $RES. STOP before media creation." ;;
esac
[ ! -L "$WORK_DIR/MontereyMigration.app" ] || mm_fail "Staged MontereyMigration.app path is a symlink. Refusing to replace it. STOP before media creation."
rm -rf "$WORK_DIR/MontereyMigration.app" || mm_fail "Removing the previous staged MontereyMigration.app copy failed. STOP before media creation."
[ ! -e "$WORK_DIR/MontereyMigration.app" ] || mm_fail "Previous staged MontereyMigration.app copy still present after removal. STOP before media creation; no merged copy will be made."
ditto "$APP_ROOT" "$WORK_DIR/MontereyMigration.app" || mm_fail "Copying MontereyMigration.app into $WORK_DIR failed. STOP before media creation."
[ -f "$WORK_DIR/MontereyMigration.app/Contents/Resources/Phase-E-RootPatch.command" ] && [ ! -L "$WORK_DIR/MontereyMigration.app/Contents/Resources/Phase-E-RootPatch.command" ] || mm_fail "Staged MontereyMigration.app copy lacks a real Phase-E-RootPatch.command. STOP before media creation."
_staged_ver=$(app_short_version "$WORK_DIR/MontereyMigration.app")
[ "$_staged_ver" = "$MM_VERSION" ] || mm_fail "Staged MontereyMigration.app version is '${_staged_ver:-unreadable}', not $MM_VERSION. STOP before media creation."
echo "Gate staged-app: PASS (MontereyMigration.app $MM_VERSION copied to $WORK_DIR and read back for phases E and D on Monterey)"

# --- Installer partition: carve or reuse, then media ---
if [ "$INST_PLAN" = "carve" ]; then
  # Re-read the layout immediately before the carve: the
  # container, its physical store, ceiling, and the absence of
  # an installer partition must be exactly what the dry run
  # gated. Any drift STOPs before resizeContainer.
  _seq_before="$EXT_SEQUENCE"; _phys_before="$MON_PHYS_ID"
  _ceil_before="$MON_CEILING_BYTES"; _vol_before="$MON_VOLUME_ID"
  _extpv_before="$EXT_PV_SIZE_BYTES"; _ubpv_before="$UBUNTU_PV_SIZE_BYTES"
  mm_layout_inventory
  [ "$LAYOUT_OK" = 1 ] || mm_fail "Layout cannot be re-verified before the installer carve: $LAYOUT_ERROR. Refusing resizeContainer. Installer media was not created."
  [ "$EXT_SEQUENCE" = "$_seq_before" ] && [ "$MON_PHYS_ID" = "$_phys_before" ] && \
  [ "$MON_CEILING_BYTES" = "$_ceil_before" ] && [ "$MON_VOLUME_ID" = "$_vol_before" ] && \
  [ "$INST_COUNT" = 0 ] || mm_fail "Layout drifted between the dry run and the installer carve (sequence '$EXT_SEQUENCE', container store $MON_PHYS_ID, ceiling $MON_CEILING_BYTES bytes, installer partitions $INST_COUNT). Refusing resizeContainer. Installer media was not created."
  echo "Carving installer partition exactly as planned: sudo diskutil apfs resizeContainer $MON_PHYS_ID ${NEW_CEILING_GB}g JHFS+ $INSTALLER_PART_NAME 0 (admin password prompt is expected) ..."
  sudo diskutil apfs resizeContainer "$MON_PHYS_ID" "${NEW_CEILING_GB}g" JHFS+ "$INSTALLER_PART_NAME" 0 || mm_fail "diskutil apfs resizeContainer failed. No other disk was touched. If the partition was created, re-running phase B reuses it after identity checks; report the output above exactly."
  mm_layout_inventory
  [ "$LAYOUT_OK" = 1 ] || mm_fail "Layout cannot be verified after the installer carve: $LAYOUT_ERROR. STOP — do not boot the installer; report the layout exactly."
  [ "$INST_COUNT" = 1 ] && [ "$INST_PART_NAME" = "$INSTALLER_PART_NAME" ] || mm_fail "After the carve, installer partitions found: $INST_COUNT (name '${INST_PART_NAME:-none}'), expected exactly 1 named $INSTALLER_PART_NAME. STOP — installer media was not created; report exactly."
  [ "$MON_VOLUME_ID" = "$_vol_before" ] || mm_fail "Monterey target volume identifier changed across the carve ($_vol_before to $MON_VOLUME_ID). STOP — installer media was not created; report exactly."
  [ "$EXT_PV_SIZE_BYTES" = "$_extpv_before" ] && [ "$UBUNTU_PV_SIZE_BYTES" = "$_ubpv_before" ] || mm_fail "A CoreStorage physical volume size changed across the carve (external1TB $_extpv_before to $EXT_PV_SIZE_BYTES bytes; Ubuntu $_ubpv_before to $UBUNTU_PV_SIZE_BYTES bytes). STOP — installer media was not created; report exactly."
  _free_gb=$(mm_gb_of "$MON_FREE_BYTES")
  [ "$_free_gb" -ge "$MIN_FREE_GB" ] || mm_fail "After the carve the Monterey container has ${_free_gb} GB free ($MON_FREE_BYTES bytes), below the ${MIN_FREE_GB} GB floor. STOP — installer media was not created; report exactly."
  echo "Gate installer-carve: PASS (container $MON_CONTAINER now $(mm_gb_of "$MON_CEILING_BYTES") GB ceiling, ${_free_gb} GB free; installer partition $INST_PART_ID named $INST_PART_NAME, $(mm_gb_of "$INST_PART_SIZE_BYTES") GB; target volume $MON_VOLUME_ID and both CoreStorage stacks unchanged)"
  mm_state "PHASE_B_INSTALLER_CARVED installer_partition=$INST_PART_ID container=$MON_CONTAINER container_store=$MON_PHYS_ID ceiling_bytes=$MON_CEILING_BYTES external_whole=$EXT_WHOLE"
fi

verify_installer_partition "$INST_PART_ID"
if [ "$INST_PLAN" = "reuse" ]; then
  [ "$INST_FP" = "$INST_FP_SAVED" ] || mm_fail "Installer partition fingerprint changed between the dry run and the write (was $INST_FP_SAVED). Refusing to erase a swapped partition. Nothing was erased."
  echo "Gate installer-fingerprint: PASS (unchanged immediately before write)"
fi
# createinstallmedia needs a mounted volume path. Mount the
# verified partition if it is not mounted, then re-verify.
case "$INST_MOUNT" in
  "$VOLUMES_DIR"/*|/Volumes/*) : ;;
  *)
    echo "Mounting installer partition $INST_PART_ID (admin password prompt is expected) ..."
    sudo diskutil mount "$INST_PART_ID" || mm_fail "Mounting installer partition $INST_PART_ID failed. Nothing was erased."
    verify_installer_partition "$INST_PART_ID" ;;
esac
[ -d "$INST_MOUNT" ] && [ ! -L "$INST_MOUNT" ] || mm_fail "Installer partition mount point '$INST_MOUNT' is not a real directory (or is a symlink). Refusing to erase through it. Nothing was erased."
# Final fingerprint re-verification immediately before the erase.
verify_installer_partition "$INST_PART_ID"
echo "Gate installer-fingerprint: PASS ($INST_PART_ID named '$INST_NAME_SEEN' on $EXT_WHOLE, mounted at $INST_MOUNT; target volume $VOLUME_ID is a different identifier and is not touched)"

echo "Creating Monterey installer media on $INST_MOUNT (this erases installer partition $INST_PART_ID only) ..."
sudo "$CREATEINSTALLMEDIA" --volume "$INST_MOUNT" --nointeraction || mm_fail "createinstallmedia failed. The installer partition may be partially erased; the Monterey target volume and every other partition were not touched. Re-run phase B to retry media creation on the same partition."
# Read-back: createinstallmedia renames the volume to
# Install macOS Monterey. Verify by partition identifier, not
# by the old mount path.
verify_installer_partition "$INST_PART_ID"
[ "$INST_NAME_SEEN" = "$INSTALLER_MEDIA_NAME" ] || mm_fail "Installer media read-back FAILED: partition $INST_PART_ID is named '$INST_NAME_SEEN', not '$INSTALLER_MEDIA_NAME' after createinstallmedia. STOP — do not boot it; report exactly."
case "$INST_MOUNT" in
  "$VOLUMES_DIR"/*|/Volumes/*) : ;;
  *) mm_fail "Installer media read-back FAILED: $INST_PART_ID mount point is '${INST_MOUNT:-none}' after createinstallmedia. STOP — do not boot it; report exactly." ;;
esac
[ -d "$INST_MOUNT/Install macOS Monterey.app" ] || mm_fail "Installer media read-back FAILED: no 'Install macOS Monterey.app' at the root of $INST_MOUNT. STOP — do not boot it; report the volume contents exactly."
if [ -f "$INST_MOUNT/System/Library/CoreServices/boot.efi" ]; then
  _media_boot="System/Library/CoreServices/boot.efi"
elif [ -f "$INST_MOUNT/.IABootFiles/boot.efi" ]; then
  _media_boot=".IABootFiles/boot.efi"
else
  mm_fail "Installer media read-back FAILED: no boot.efi at System/Library/CoreServices/boot.efi or .IABootFiles/boot.efi on $INST_MOUNT. STOP — do not boot it; report the volume contents exactly."
fi
echo "Gate installer-media: PASS (createinstallmedia completed on partition $INST_PART_ID; volume renamed '$INSTALLER_MEDIA_NAME', mounted at $INST_MOUNT, installer app and boot path $_media_boot read back)"
mm_state "PHASE_B_MEDIA_READY installer_partition=$INST_PART_ID installer_volume=\"$INSTALLER_MEDIA_NAME\" container=$VOLUME_CONTAINER container_store=$MON_PHYS_ID external_whole=$EXT_WHOLE cleanup=\"after phase D PASS: eraseVolume free the installer partition, then apfs resizeContainer the container store to 0 to reclaim\""

# --- Reuse the Monterey APFS volume (never erase) ---
echo "Reusing existing '$TARGET_VOLUME' volume $VOLUME_ID in container $VOLUME_CONTAINER; the target volume was not erased and no partition other than the installer partition changed."
echo "Gate target-volume: PASS ('$TARGET_VOLUME' verified in $VOLUME_CONTAINER, route $SPACE_ROUTE)"

echo "Disk layout of external whole disk $EFI_WHOLE (OpenCore is on its EFI partition $EFI_ID):"
diskutil list "$EFI_WHOLE" 2>/dev/null || true
mm_state "PHASE_B_READY container=$VOLUME_CONTAINER boot_container=$BOOT_CONTAINER volume=$TARGET_VOLUME volume_id=$VOLUME_ID installer_partition=$INST_PART_ID installer_volume=\"$INSTALLER_MEDIA_NAME\" space_route=$SPACE_ROUTE staging_route=$STAGING_ROUTE work_dir=\"$WORK_DIR\" installer_app=\"$INSTALLER_APP\" oclp_app=\"$OCLP_APP\" install_target=\"$INSTALL_TARGET\" efi_partition=$EFI_ID boot_whole=$BOOT_WHOLE external_whole=$EFI_WHOLE internal_whole=$INTERNAL_WHOLE"
echo "Phase B resolved: OpenCore installed to external EFI $EFI_ID, installer media ready on partition $INST_PART_ID ('$INSTALLER_MEDIA_NAME') on the external 1 TB disk, '$TARGET_VOLUME' volume ready. No removable device was used."
echo "Next: PHASE-C.md — boot selection only. No OCLP GUI step exists. Do not improvise past a stop condition."
