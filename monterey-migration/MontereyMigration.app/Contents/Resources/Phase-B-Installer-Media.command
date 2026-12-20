#!/bin/bash
# Phase-B-Installer-Media.command — installer media + Monterey volume.
# Dry run first. Phase B runs only after phase S provisioned the
# Monterey container; before that it STOPs plainly directing the
# owner to phase S first. After ARM (and a second typed
# confirmation naming the exact USB device), this phase:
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
#   4. re-verifies the USB device fingerprint immediately before
#      createinstallmedia erases that USB device — and only that device,
#   5. verifies and reuses the Monterey APFS volume phase S
#      provisioned in its own external container. Phase B never
#      adds a volume: no addVolume, no partition change.
# It never erases a whole disk and never touches the internal
# disk, the Ubuntu stack, either booter, or the Catalina volume.
# Its only external1TB writes are the two staged apps under
# external1TB/Applications. The USB device is never auto-picked:
# set MONTEREY_USB_DEVICE to the whole-disk identifier after
# reading the candidate list this script prints. Ambiguity is a
# STOP. The USB volume createinstallmedia will erase is resolved
# and verified to belong to that fingerprinted device in the dry
# run, before ARM, whether it was auto-discovered or named by
# MONTEREY_USB_VOLUME.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
. "$RES/lib/common.sh"
mm_init B
mm_gates_ab

OCLP_PKG="$WORK_DIR/OpenCore-Patcher.pkg"
INSTALLER_PKG="$WORK_DIR/InstallAssistant.pkg"
USB_DEVICE="${MONTEREY_USB_DEVICE:-}"

# --- USB device fingerprint (read-only) ---
# Prints candidate external whole disks, then requires an explicit
# device. Fingerprint: identifier, media name, size bytes, protocol,
# location. Re-verified immediately before the erase.
usb_fingerprint() { # $1 device; sets FP_* globals or STOPs
  _info=$(diskutil info "$1" 2>/dev/null) || mm_fail "diskutil cannot read $1. Refusing to guess a device. Nothing was changed."
  FP_ID=$(info_field "$_info" "Device Identifier")
  FP_WHOLE=$(info_field "$_info" "Part of Whole")
  FP_LOCATION=$(info_field "$_info" "Device Location")
  FP_PROTOCOL=$(info_field "$_info" "Protocol")
  FP_MEDIA=$(info_field "$_info" "Device / Media Name")
  _size_field=$(info_field "$_info" "Disk Size")
  FP_SIZE_BYTES=$(printf '%s' "$_size_field" | awk -F'[()]' '{print $2}' | awk '{print $1}')
  case "$FP_SIZE_BYTES" in ''|*[!0-9]*) FP_SIZE_BYTES=0 ;; esac
  FP_SIZE_GB=$(( FP_SIZE_BYTES / 1000000000 ))
  echo "USB candidate fingerprint: device=$1 id=${FP_ID:-unknown} whole=${FP_WHOLE:-unknown} location=${FP_LOCATION:-unknown} protocol=${FP_PROTOCOL:-unknown} media='${FP_MEDIA:-unknown}' size=${FP_SIZE_GB} GB ($FP_SIZE_BYTES bytes)"
  [ -n "$FP_ID" ] || mm_fail "Cannot identify $1. Refusing. Nothing was changed."
  case "$FP_ID" in
    *s[0-9]*) mm_fail "$1 is a partition ($FP_ID), not a whole disk. Name the whole disk by its /dev/diskN identifier. Nothing was changed." ;;
  esac
  [ "$FP_LOCATION" = "External" ] || mm_fail "$1 reports Device Location '${FP_LOCATION:-unknown}', not External. Refusing to erase a non-external device. Nothing was changed."
  [ "$FP_PROTOCOL" = "USB" ] || mm_fail "$1 reports Protocol '${FP_PROTOCOL:-unknown}', not USB. Installer media must be a USB device. Nothing was changed."
  # BOOT_WHOLE and the container identifiers are synthesized disks
  # and the LV identifiers are virtual disks, not physical disks;
  # comparing them here refuses a device that somehow reports one
  # of those identifiers. The physical guards are location
  # External and USB protocol above, inequality with the external
  # data disk and the internal disk below, and the size-class
  # refusal after them. Layout is always verified by this point:
  # phase B does not reach the USB prompt before Monterey is
  # provisioned and the full layout passes.
  [ "$FP_ID" != "$BOOT_WHOLE" ] || mm_fail "$1 reports the boot container identifier ($BOOT_WHOLE). Refusing. Nothing was changed."
  [ "$FP_ID" != "$EXT_WHOLE" ] || mm_fail "$1 is the external data disk $EXT_WHOLE holding the external1TB stack, the Monterey container, and the Ubuntu stack. Refusing to erase it. Nothing was changed."
  [ "$FP_ID" != "$INTERNAL_WHOLE" ] || mm_fail "$1 is the internal disk $INTERNAL_WHOLE holding Catalina. Refusing. Nothing was changed."
  [ "$FP_ID" != "$TARGET_CONTAINER" ] || mm_fail "$1 reports the Monterey container identifier ($TARGET_CONTAINER). Refusing. Nothing was changed."
  [ "$FP_ID" != "$EXT_LV_ID" ] && [ "$FP_ID" != "$UBUNTU_LV_ID" ] || mm_fail "$1 reports a CoreStorage logical volume identifier ($FP_ID). Refusing. Nothing was changed."
  # A further guard: refuse any device whose size class matches the
  # 1 TB external data disk.
  [ "$FP_SIZE_GB" -lt 900 ] || mm_fail "$1 is ${FP_SIZE_GB} GB — the size class of the external data disk. Refusing to erase it. Nothing was changed."
  [ "$FP_SIZE_GB" -ge 16 ] || mm_fail "$1 is ${FP_SIZE_GB} GB; Monterey installer media needs a USB device of at least 16 GB. Nothing was changed."
  [ "$FP_SIZE_GB" -le 256 ] || mm_fail "$1 is ${FP_SIZE_GB} GB; refusing to erase a device over 256 GB as installer media. Nothing was changed."
}

if [ -z "$USB_DEVICE" ]; then
  echo "External disks visible to diskutil (read-only listing):"
  diskutil list external 2>/dev/null || diskutil list 2>/dev/null || true
  printf "Type the exact whole-disk USB device createinstallmedia may erase (its /dev/diskN identifier), anything else to stop: "
  IFS= read -r USB_DEVICE || USB_DEVICE=""
  case "$USB_DEVICE" in
    /dev/disk[0-9]*) : ;;
    *) mm_fail "No USB device named ('$USB_DEVICE'). Ambiguity is a STOP: name the exact whole-disk USB device (16-256 GB), or set MONTEREY_USB_DEVICE=/dev/diskN before running. Nothing was changed." ;;
  esac
fi
usb_fingerprint "$USB_DEVICE"
FP_SAVED="$FP_ID|$FP_MEDIA|$FP_SIZE_BYTES|$FP_PROTOCOL|$FP_LOCATION"

# --- Resolve and verify the USB volume to erase (dry run, pre-ARM) ---
# Every source of USB_VOLUME (MONTEREY_USB_VOLUME env value and
# auto-discovery) is verified the same way: diskutil must report the
# volume's Part of Whole as the fingerprinted USB device. A typo
# naming another mounted volume (for example external1TB) STOPs here,
# before ARM, before any install, and createinstallmedia never runs.
verify_usb_volume() { # $1 volume path
  [ -d "$1" ] || mm_fail "USB volume '$1' is not a mounted volume directory. Refusing to aim the erase at it. Nothing was changed."
  _vi=$(diskutil info "$1" 2>/dev/null) || mm_fail "diskutil cannot read USB volume '$1'. Refusing to aim the erase at an unreadable volume. Nothing was changed."
  _vwhole=$(info_field "$_vi" "Part of Whole")
  _vid=$(info_field "$_vi" "Device Identifier")
  [ "$_vwhole" = "$FP_ID" ] || mm_fail "USB volume '$1' does not belong to the fingerprinted USB device: diskutil reports Part of Whole '${_vwhole:-unknown}' (volume ${_vid:-unknown}), not $FP_ID ($USB_DEVICE, $FP_MEDIA). Refusing to erase a volume on another disk; check for a typo — external1TB, Catalina, and every other mounted volume are never erase targets. Nothing was changed."
  echo "Gate USB-volume: PASS ($1 is ${_vid:-unknown} on $FP_ID, the fingerprinted USB device)"
}
resolve_usb_volume() {
  USB_NEEDS_FORMAT=0
  USB_VOLUME="${MONTEREY_USB_VOLUME:-}"
  if [ -n "$USB_VOLUME" ]; then
    verify_usb_volume "$USB_VOLUME"
    return
  fi
  _found=""; _found_list=""; _count=0
  for _v in "$VOLUMES_DIR"/*; do
    [ -d "$_v" ] || continue
    _vi=$(diskutil info "$_v" 2>/dev/null) || continue
    if [ "$(info_field "$_vi" "Part of Whole")" = "$FP_ID" ]; then
      _found="$_v"; _found_list="$_found_list $_v"; _count=$(( _count + 1 ))
    fi
  done
  if [ "$_count" = 0 ]; then
    # Blank or unformatted USB: no GUI step is assigned. The dry
    # run plans a scripted eraseDisk of the fingerprinted device
    # only, after ARM and the typed device confirmation, and the
    # resulting volume is verified against the fingerprint before
    # createinstallmedia.
    USB_NEEDS_FORMAT=1
    USB_VOLUME="$VOLUMES_DIR/USBINSTALL"
    echo "Gate USB-volume: PLAN (0 mounted volumes on $USB_DEVICE; after ARM and typed device confirmation this script will run exactly: diskutil eraseDisk JHFS+ USBINSTALL GPT $USB_DEVICE — that device only — then verify $USB_VOLUME belongs to $FP_ID before createinstallmedia)"
    return
  fi
  if [ "$_count" != 1 ]; then
    mm_fail "Found $_count mounted volumes on $USB_DEVICE ($FP_MEDIA):$_found_list — exactly 1 is required to name the erase target unambiguously, and this is checked now, in the dry run, before ARM. Remedy: eject or unmount the volumes on that USB device you do not intend to erase, or set MONTEREY_USB_VOLUME=/Volumes/NAME to one mounted volume on $USB_DEVICE (it is verified against the fingerprint before ARM either way), then re-run phase B. Nothing was changed."
  fi
  USB_VOLUME="$_found"
  verify_usb_volume "$USB_VOLUME"
}
resolve_usb_volume
echo "USB volume to erase: $USB_VOLUME on $USB_DEVICE"

# Target volume check, before ARM. The space gate already proved
# exactly one Monterey volume in its own external container in the
# recorded position; verify it once more by diskutil info and
# reuse it. Phase B never adds a volume.
_minfo=$(diskutil info "$MON_VOLUME_ID" 2>/dev/null) || mm_fail "Monterey volume $MON_VOLUME_ID is in the layout but diskutil cannot read it. Refusing to use it. Nothing was changed."
_mcontainer=$(info_field "$_minfo" "APFS Container")
[ "$_mcontainer" = "$MON_CONTAINER" ] || mm_fail "Monterey volume $MON_VOLUME_ID reports APFS Container ${_mcontainer:-unknown}, not $MON_CONTAINER from the layout inventory. Ambiguous — refusing. Nothing was changed."
VOLUME_CONTAINER="$MON_CONTAINER"; VOLUME_ID="$MON_VOLUME_ID"
echo "Gate target-volume: PASS (Monterey volume $VOLUME_ID provisioned by phase S in its own external container $VOLUME_CONTAINER, physical store $MON_PHYS_ID on $EXT_WHOLE; phase B will reuse it and will not run addVolume)"

[ ! -L "$USB_VOLUME" ] || mm_fail "USB volume $USB_VOLUME is a symlink. Refusing to erase through a redirect. Nothing was changed."
echo "OpenCore will be built by the OCLP command line and installed to EFI partition $EXT_EFI_ID on external physical disk $EXT_WHOLE; no OCLP GUI step exists."
echo "Phase A artifacts expected in $WORK_DIR on $STAGING_ROUTE (presence and pinned size checked now in the dry run; hash and signature re-verified after ARM, before any write)."
[ -f "$OCLP_PKG" ] && [ ! -L "$OCLP_PKG" ] && [ "$(file_size "$OCLP_PKG")" = "$OCLP_SIZE" ] || mm_fail "OpenCore-Patcher.pkg is missing, symlinked, or not the pinned $OCLP_SIZE bytes at $OCLP_PKG. Run phase A first. Nothing was changed."
[ -f "$INSTALLER_PKG" ] && [ ! -L "$INSTALLER_PKG" ] && [ "$(file_size "$INSTALLER_PKG")" = "$INSTALLER_SIZE" ] || mm_fail "InstallAssistant.pkg is missing, symlinked, or not the pinned $INSTALLER_SIZE bytes at $INSTALLER_PKG. Run phase A first. Nothing was changed."
echo "Gate artifacts-present: PASS (both pinned packages present at exact size in $WORK_DIR)"
echo "Installer app will be staged at $INSTALLER_APP (installer -target $INSTALL_TARGET); OpenCore-Patcher.app at $OCLP_APP."
VOLUME_PLAN="reuse the existing Monterey volume $VOLUME_ID in container $VOLUME_CONTAINER (no addVolume, no partition change)"
if ! mm_arm "install the Monterey installer app to $INSTALLER_APP and OpenCore-Patcher.app to $OCLP_APP (staging route $STAGING_ROUTE), build OpenCore by command line for $EXPECTED_MODEL and install it to EFI partition $EXT_EFI_ID on external physical disk $EXT_WHOLE, ERASE USB volume $USB_VOLUME on device $USB_DEVICE ($FP_MEDIA, ${FP_SIZE_GB} GB) as Monterey installer media, and $VOLUME_PLAN. The internal disk, Ubuntu stack, booters, and Catalina volume are not touched; external1TB writes are the staged apps, the OpenCore build folder, and a copy of MontereyMigration.app for phases E and D."; then
  exit 0
fi
printf "Second confirmation: type the exact device identifier %s to authorize erasing it: " "$USB_DEVICE"
IFS= read -r _confirm || _confirm=""
[ "$_confirm" = "$USB_DEVICE" ] || mm_fail "Device confirmation did not match $USB_DEVICE. Nothing was changed."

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

# --- Re-verify fingerprint immediately before the write ---
usb_fingerprint "$USB_DEVICE"
[ "$FP_ID|$FP_MEDIA|$FP_SIZE_BYTES|$FP_PROTOCOL|$FP_LOCATION" = "$FP_SAVED" ] || mm_fail "USB device fingerprint changed between the dry run and the write (was $FP_SAVED). Refusing to erase a swapped device. Nothing was erased."
echo "Gate USB-fingerprint: PASS (unchanged immediately before write)"
if [ "${USB_NEEDS_FORMAT:-0}" = 1 ]; then
  echo "Formatting blank USB device exactly as planned: diskutil eraseDisk JHFS+ USBINSTALL GPT $USB_DEVICE"
  diskutil eraseDisk JHFS+ USBINSTALL GPT "$USB_DEVICE" || mm_fail "diskutil eraseDisk on $USB_DEVICE failed. No other disk was touched. Report the output above exactly."
fi
verify_usb_volume "$USB_VOLUME"

echo "Creating Monterey installer media on $USB_VOLUME (this erases $USB_DEVICE) ..."
sudo "$CREATEINSTALLMEDIA" --volume "$USB_VOLUME" --nointeraction || mm_fail "createinstallmedia failed. The USB device may be partially erased; no volume was created and no other disk was touched. Re-run phase B to retry media creation."
echo "Gate installer-media: PASS (createinstallmedia completed on $USB_DEVICE)"
mm_state "PHASE_B_MEDIA_READY usb=$USB_DEVICE media=$FP_MEDIA size_bytes=$FP_SIZE_BYTES"

# --- Reuse the Monterey APFS volume (never erase, never add) ---
echo "Reusing existing '$TARGET_VOLUME' volume $VOLUME_ID in container $VOLUME_CONTAINER; addVolume is not run and no partition changes."
echo "Gate target-volume: PASS ('$TARGET_VOLUME' verified in $VOLUME_CONTAINER, route $SPACE_ROUTE)"

echo "Disk layout of external whole disk $EFI_WHOLE (OpenCore is on its EFI partition $EFI_ID):"
diskutil list "$EFI_WHOLE" 2>/dev/null || true
mm_state "PHASE_B_READY container=$VOLUME_CONTAINER boot_container=$BOOT_CONTAINER volume=$TARGET_VOLUME volume_id=$VOLUME_ID space_route=$SPACE_ROUTE staging_route=$STAGING_ROUTE work_dir=\"$WORK_DIR\" installer_app=\"$INSTALLER_APP\" oclp_app=\"$OCLP_APP\" install_target=\"$INSTALL_TARGET\" efi_partition=$EFI_ID boot_whole=$BOOT_WHOLE external_whole=$EFI_WHOLE internal_whole=$INTERNAL_WHOLE"
echo "Phase B resolved: OpenCore installed to external EFI $EFI_ID, installer media ready, '$TARGET_VOLUME' volume ready."
echo "Next: PHASE-C.md — boot selection only. No OCLP GUI step exists. Do not improvise past a stop condition."
