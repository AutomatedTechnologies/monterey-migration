#!/bin/bash
# Phase-B-Installer-Media.command — installer media + Monterey volume.
# Dry run first. After ARM (and a second typed confirmation naming the
# exact USB device), this phase:
#   1. re-verifies both phase A artifacts (pins + signatures),
#   2. installs the pinned InstallAssistant.pkg over any pre-existing
#      app at the staging installer-app path, and verifies its
#      identity (exact name, pinned app version for Monterey 12.7.6
#      build 21H1320, createinstallmedia present, Apple anchor),
#   3. installs the pinned OpenCore-Patcher.pkg over any pre-existing
#      app at the staging OpenCore-Patcher.app path, and verifies
#      its version is exactly 2.5.1 (GUI use is phase C),
# Staging paths are route-decided and gated before ARM
# (mm_staging_plan): space route stages both apps under
# /Volumes/external1TB/Applications with installer -target
# /Volumes/external1TB, never on the Catalina container with its
# 12 GB free; legacy route uses /Applications with -target /.
#   4. re-verifies the USB device fingerprint immediately before
#      createinstallmedia erases that USB device — and only that device,
#   5. ensures the Monterey APFS volume: when phase S provisioned it
#      in its own container, verifies and reuses it with no addVolume;
#      when no Monterey volume exists and the Catalina container
#      meets the floor, adds it there (legacy same-container route).
# It never erases a whole disk and never touches the internal High
# Sierra disk, the Ubuntu partition, or the Catalina volume. On the
# space route its only external1TB writes are the staging work dir
# reads and the two staged apps under external1TB/Applications.
# The USB device is never auto-picked: set MONTEREY_USB_DEVICE to the
# whole-disk identifier (for example /dev/disk3) after reading the
# candidate list this script prints. Ambiguity is a STOP. The USB
# volume createinstallmedia will erase is resolved and verified to
# belong to that fingerprinted device in the dry run, before ARM,
# whether it was auto-discovered or named by MONTEREY_USB_VOLUME.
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
    *s[0-9]*) mm_fail "$1 is a partition ($FP_ID), not a whole disk. Name the whole disk (for example /dev/disk3). Nothing was changed." ;;
  esac
  [ "$FP_LOCATION" = "External" ] || mm_fail "$1 reports Device Location '${FP_LOCATION:-unknown}', not External. Refusing to erase a non-external device. Nothing was changed."
  [ "$FP_PROTOCOL" = "USB" ] || mm_fail "$1 reports Protocol '${FP_PROTOCOL:-unknown}', not USB. Installer media must be a USB device. Nothing was changed."
  # BOOT_WHOLE and the container identifiers are synthesized disks,
  # not physical disks; comparing them here only refuses a device
  # that somehow reports a container's identifier. The physical
  # guards are location External and USB protocol above, inequality
  # with the layout's external whole disk and internal whole disk
  # below, and the size-class refusal after them.
  [ "$FP_ID" != "$BOOT_WHOLE" ] || mm_fail "$1 reports the boot container identifier ($BOOT_WHOLE). Refusing. Nothing was changed."
  if [ "$LAYOUT_OK" = 1 ]; then
    [ "$FP_ID" != "$EXT_WHOLE" ] || mm_fail "$1 is the external data disk $EXT_WHOLE holding external1TB, the Catalina container, and Ubuntu. Refusing to erase it. Nothing was changed."
    [ -z "$INTERNAL_WHOLE" ] || [ "$FP_ID" != "$INTERNAL_WHOLE" ] || mm_fail "$1 is the internal disk $INTERNAL_WHOLE. Refusing. Nothing was changed."
    [ "$FP_ID" != "$TARGET_CONTAINER" ] || mm_fail "$1 reports the target container identifier ($TARGET_CONTAINER). Refusing. Nothing was changed."
  fi
  # A further guard: refuse any device whose size class matches the
  # 1 TB external data disk.
  [ "$FP_SIZE_GB" -lt 900 ] || mm_fail "$1 is ${FP_SIZE_GB} GB — the size class of the external data disk. Refusing to erase it. Nothing was changed."
  [ "$FP_SIZE_GB" -ge 16 ] || mm_fail "$1 is ${FP_SIZE_GB} GB; Monterey installer media needs a USB device of at least 16 GB. Nothing was changed."
  [ "$FP_SIZE_GB" -le 256 ] || mm_fail "$1 is ${FP_SIZE_GB} GB; refusing to erase a device over 256 GB as installer media. Nothing was changed."
}

if [ -z "$USB_DEVICE" ]; then
  echo "External disks visible to diskutil (read-only listing):"
  diskutil list external 2>/dev/null || diskutil list 2>/dev/null || true
  printf "Type the exact whole-disk USB device createinstallmedia may erase (for example /dev/disk3), anything else to stop: "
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
    mm_fail "Found 0 mounted volumes on $USB_DEVICE ($FP_MEDIA); exactly 1 is required to name the erase target unambiguously, and this is checked now, in the dry run, before ARM. A blank or unformatted USB device mounts no volume. Remedy (owner step, fail-closed; this package never formats a disk itself): first confirm the fingerprint above matches the physical USB device you may erase, then format that device only — in Disk Utility choose View, then Show All Devices, select the whole USB disk ($FP_MEDIA, ${FP_SIZE_GB} GB, $USB_DEVICE), click Erase, name it USBINSTALL, format Mac OS Extended (Journaled), scheme GUID Partition Map; or run exactly: diskutil eraseDisk JHFS+ USBINSTALL GPT $USB_DEVICE — then re-run phase B. Do not format any other disk. Nothing was changed."
  fi
  if [ "$_count" != 1 ]; then
    mm_fail "Found $_count mounted volumes on $USB_DEVICE ($FP_MEDIA):$_found_list — exactly 1 is required to name the erase target unambiguously, and this is checked now, in the dry run, before ARM. Remedy: eject or unmount the volumes on that USB device you do not intend to erase, or set MONTEREY_USB_VOLUME=/Volumes/NAME to one mounted volume on $USB_DEVICE (it is verified against the fingerprint before ARM either way), then re-run phase B. Nothing was changed."
  fi
  USB_VOLUME="$_found"
  verify_usb_volume "$USB_VOLUME"
}
resolve_usb_volume
echo "USB volume to erase: $USB_VOLUME on $USB_DEVICE"

# Target volume check, before ARM. Layout inventory (mm_gates_ab)
# classifies any existing Monterey volume; ambiguity already STOPped
# there. Space route: verify the provisioned volume identity and
# container, record it, and never addVolume. Legacy route: reuse a
# Monterey volume in the Catalina container, or add it there when
# none exists and that container meets the floor (gate above).
VOLUME_EXISTS=0; VOLUME_CONTAINER="$CONTAINER"; VOLUME_ID=""
if [ "$LAYOUT_OK" = 1 ]; then
  case "$MON_ROUTE" in
    own-container|catalina-container)
      _minfo=$(diskutil info "$MON_VOLUME_ID" 2>/dev/null) || mm_fail "Monterey volume $MON_VOLUME_ID is in the layout but diskutil cannot read it. Refusing to use it. Nothing was changed."
      _mcontainer=$(info_field "$_minfo" "APFS Container")
      [ -z "$_mcontainer" ] || [ "$_mcontainer" = "$MON_CONTAINER" ] || mm_fail "Monterey volume $MON_VOLUME_ID reports APFS Container $_mcontainer, not $MON_CONTAINER from the layout inventory. Ambiguous — refusing. Nothing was changed."
      VOLUME_EXISTS=1; VOLUME_CONTAINER="$MON_CONTAINER"; VOLUME_ID="$MON_VOLUME_ID"
      if [ "$MON_ROUTE" = "own-container" ]; then
        echo "Gate target-volume: PASS (Monterey volume $VOLUME_ID already provisioned by phase S in its own container $VOLUME_CONTAINER; phase B will reuse it and will not run addVolume)"
      else
        echo "Volume '$TARGET_VOLUME' ($VOLUME_ID) already exists in the Catalina container $VOLUME_CONTAINER — phase B will reuse it, not recreate it."
      fi
      ;;
    none)
      echo "No Monterey volume yet; phase B will add '$TARGET_VOLUME' to the Catalina container $CONTAINER after ARM (legacy same-container route)."
      ;;
    *)
      mm_fail "Monterey volume state is ambiguous (route $MON_ROUTE, count $MON_COUNT). Refusing. Nothing was changed."
      ;;
  esac
elif [ -d "$TARGET_MOUNT" ]; then
  _tinfo=$(diskutil info "$TARGET_MOUNT" 2>/dev/null) || mm_fail "A volume is mounted at $TARGET_MOUNT but diskutil cannot read it. Refusing. Nothing was changed."
  _tcontainer=$(info_field "$_tinfo" "APFS Container")
  [ "$_tcontainer" = "$CONTAINER" ] || mm_fail "A volume named '$TARGET_VOLUME' already exists in container ${_tcontainer:-unknown}, not the Catalina container $CONTAINER. Refusing to use it. Nothing was changed."
  echo "Volume '$TARGET_VOLUME' already exists in container $CONTAINER — phase B will reuse it, not recreate it."
  VOLUME_EXISTS=1; VOLUME_CONTAINER="$CONTAINER"
fi

echo "Phase A artifacts expected in $WORK_DIR on $STAGING_ROUTE (re-verified after ARM, before any write)."
echo "Installer app will be staged at $INSTALLER_APP (installer -target $INSTALL_TARGET); OpenCore-Patcher.app at $OCLP_APP."
if [ "$VOLUME_EXISTS" = 1 ]; then
  VOLUME_PLAN="reuse the existing Monterey volume ${VOLUME_ID:-$TARGET_VOLUME} in container $VOLUME_CONTAINER (no addVolume)"
else
  VOLUME_PLAN="add APFS volume '$TARGET_VOLUME' to container $CONTAINER"
fi
if ! mm_arm "install the Monterey installer app to $INSTALLER_APP and OpenCore-Patcher.app to $OCLP_APP (staging route $STAGING_ROUTE), ERASE USB volume $USB_VOLUME on device $USB_DEVICE ($FP_MEDIA, ${FP_SIZE_GB} GB) as Monterey installer media, and $VOLUME_PLAN. Internal High Sierra, Ubuntu, and the Catalina volume are not touched; external1TB writes are the staged apps only on the space route."; then
  exit 0
fi
printf "Second confirmation: type the exact device identifier %s to authorize erasing it: " "$USB_DEVICE"
IFS= read -r _confirm || _confirm=""
[ "$_confirm" = "$USB_DEVICE" ] || mm_fail "Device confirmation did not match $USB_DEVICE. Nothing was changed."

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

# --- Install OpenCore Patcher app (GUI steps are phase C) ---
# Always install the pinned package, over any pre-existing app, then
# gate the app version exactly; existence alone never passes.
if [ -d "$OCLP_APP" ]; then
  echo "Pre-existing $OCLP_APP found; installing the pinned OpenCore-Patcher.pkg over it (a pre-existing app never bypasses the pin)."
fi
echo "Installing pinned OpenCore-Patcher.pkg to $INSTALL_TARGET (admin password prompt is expected) ..."
sudo installer -pkg "$OCLP_PKG" -target "$INSTALL_TARGET" || mm_fail "OpenCore-Patcher.pkg installation failed. Installer media was not created."
[ -d "$OCLP_APP" ] || mm_fail "OpenCore-Patcher.app not present at $OCLP_APP after package install. STOP."
OCLP_APP_VER=$(app_short_version "$OCLP_APP")
[ "$OCLP_APP_VER" = "$OCLP_VERSION" ] || mm_fail "OpenCore-Patcher.app version is '${OCLP_APP_VER:-unreadable}', not the pinned $OCLP_VERSION. STOP — refusing to proceed with an unpinned OCLP app. No media was created."
echo "Gate OCLP-app: PASS ($OCLP_APP, version $OCLP_APP_VER; building and installing OpenCore is phase C, your hands)"

# --- Re-verify fingerprint immediately before the write ---
usb_fingerprint "$USB_DEVICE"
[ "$FP_ID|$FP_MEDIA|$FP_SIZE_BYTES|$FP_PROTOCOL|$FP_LOCATION" = "$FP_SAVED" ] || mm_fail "USB device fingerprint changed between the dry run and the write (was $FP_SAVED). Refusing to erase a swapped device. Nothing was erased."
echo "Gate USB-fingerprint: PASS (unchanged immediately before write)"
verify_usb_volume "$USB_VOLUME"

echo "Creating Monterey installer media on $USB_VOLUME (this erases $USB_DEVICE) ..."
sudo "$CREATEINSTALLMEDIA" --volume "$USB_VOLUME" --nointeraction || mm_fail "createinstallmedia failed. The USB device may be partially erased; no volume was created and no other disk was touched. Re-run phase B to retry media creation."
echo "Gate installer-media: PASS (createinstallmedia completed on $USB_DEVICE)"
mm_state "PHASE_B_MEDIA_READY usb=$USB_DEVICE media=$FP_MEDIA size_bytes=$FP_SIZE_BYTES"

# --- Ensure the Monterey APFS volume (never erase, never convert) ---
if [ "$VOLUME_EXISTS" = 1 ]; then
  echo "Reusing existing '$TARGET_VOLUME' volume ${VOLUME_ID:-} in container $VOLUME_CONTAINER; addVolume is not run."
  echo "Gate target-volume: PASS ('$TARGET_VOLUME' verified in $VOLUME_CONTAINER, route $SPACE_ROUTE)"
else
  echo "Adding APFS volume '$TARGET_VOLUME' to container $CONTAINER ..."
  diskutil apfs addVolume "$CONTAINER" APFS "$TARGET_VOLUME" || mm_fail "Could not add APFS volume '$TARGET_VOLUME' to container $CONTAINER. Installer media is ready; no existing volume was changed."
  VOLUME_CONTAINER="$CONTAINER"
  echo "Gate target-volume: PASS ('$TARGET_VOLUME' added to $CONTAINER)"
fi

# Record the external disk EFI partition identity for phase C. The
# OpenCore EFI install itself is an OCLP GUI act (phase C); this
# record is the fingerprint Justin matches in the OCLP disk picker.
EFI_WHOLE="$BOOT_WHOLE"
[ "$LAYOUT_OK" = 1 ] && EFI_WHOLE="$EXT_WHOLE"
echo "Disk layout of external whole disk $EFI_WHOLE (for phase C EFI identification):"
diskutil list "$EFI_WHOLE" 2>/dev/null || true
EFI_ID=$(diskutil list "$EFI_WHOLE" 2>/dev/null | awk '/ EFI / {print $NF}' | head -1)
echo "EFI partition on $EFI_WHOLE: ${EFI_ID:-not found — STOP in phase C and report this}"
mm_state "PHASE_B_READY container=$VOLUME_CONTAINER catalina_container=$CONTAINER volume=$TARGET_VOLUME volume_id=${VOLUME_ID:-unknown} space_route=$SPACE_ROUTE staging_route=$STAGING_ROUTE work_dir=\"$WORK_DIR\" installer_app=\"$INSTALLER_APP\" oclp_app=\"$OCLP_APP\" install_target=\"$INSTALL_TARGET\" efi_partition=${EFI_ID:-unknown} boot_whole=$BOOT_WHOLE external_whole=$EFI_WHOLE"
echo "Phase B resolved: installer media ready, '$TARGET_VOLUME' volume ready, OpenCore-Patcher.app installed at $OCLP_APP."
echo "Next: PHASE-C.md — your hands, screen by screen. Do not improvise past a stop condition."
