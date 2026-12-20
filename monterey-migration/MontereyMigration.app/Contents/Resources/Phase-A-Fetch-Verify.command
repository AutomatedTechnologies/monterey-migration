#!/bin/bash
# Phase-A-Fetch-Verify.command — inventory, gates, pinned fetch.
# Dry run first: gates and plan only, no downloads. Type ARM to fetch
# OpenCore-Patcher.pkg (OCLP 2.5.1, GitHub release) and
# InstallAssistant.pkg (macOS Monterey 12.7.6, Apple CDN) into the
# staging work dir and verify size, hash, and package signature for
# both. Phase A runs only after phase S provisioned the Monterey
# container; before that it STOPs plainly directing the owner to
# phase S first. Staging is gated before ARM (mm_staging_plan) and
# always on external1TB, never the internal Catalina container
# with its about 12.7 GB not allocated and never the Monterey
# volume.
# Neither artifact is redistributed in this package; both are fetched
# at runtime, pinned, and verified. A pin mismatch is a STOP.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
. "$RES/lib/common.sh"
mm_init A
mm_gates_ab

OCLP_PKG="$WORK_DIR/OpenCore-Patcher.pkg"
INSTALLER_PKG="$WORK_DIR/InstallAssistant.pkg"
echo "Work dir: $WORK_DIR"
echo "Fetch 1: OpenCore-Patcher.pkg $OCLP_VERSION — $OCLP_SIZE bytes, SHA-256 $OCLP_SHA256"
echo "  from $OCLP_URL"
echo "Fetch 2: InstallAssistant.pkg (Monterey $TARGET_OS) — $INSTALLER_SIZE bytes, SHA-1 $INSTALLER_SHA1"
echo "  from $INSTALLER_URL"

if ! mm_arm "download the two pinned artifacts above into $WORK_DIR on $STAGING_ROUTE (about 13 GB total) and verify size, hash, and signature. No partition, volume, or system change; staging writes go only to the staging work dir named above."; then
  exit 0
fi

mkdir -p "$WORK_DIR" || mm_fail "Cannot create work dir $WORK_DIR."

fetch_pinned() { # $1 url, $2 dest, $3 size, $4 algo, $5 hash, $6 label
  if [ -f "$2" ] && [ "$(file_size "$2")" = "$3" ]; then
    echo "$6 already present at pinned size; verifying hash instead of re-downloading."
  else
    echo "Downloading $6 ..."
    rm -f "$2.part"
    curl -fL --retry 3 -o "$2.part" "$1" || mm_fail "Download of $6 failed. Partial file left at $2.part for inspection; nothing else was changed."
    mv "$2.part" "$2" || mm_fail "Cannot move downloaded $6 into place at $2."
  fi
  mm_verify_pin "$2" "$3" "$4" "$5" "$6"
}

fetch_pinned "$OCLP_URL" "$OCLP_PKG" "$OCLP_SIZE" 256 "$OCLP_SHA256" "OpenCore-Patcher.pkg"
mm_verify_oclp_signature "$OCLP_PKG"
fetch_pinned "$INSTALLER_URL" "$INSTALLER_PKG" "$INSTALLER_SIZE" 1 "$INSTALLER_SHA1" "InstallAssistant.pkg"
mm_verify_installer_signature "$INSTALLER_PKG"

mm_state "PHASE_A_VERIFIED oclp=$OCLP_PKG installer=$INSTALLER_PKG boot_container=$BOOT_CONTAINER target_container=$TARGET_CONTAINER space_route=$SPACE_ROUTE staging_route=$STAGING_ROUTE work_dir=\"$WORK_DIR\" installer_app=\"$INSTALLER_APP\" oclp_app=\"$OCLP_APP\" install_target=\"$INSTALL_TARGET\" boot_whole=$BOOT_WHOLE external_whole=$EXT_WHOLE"
echo "Phase A resolved: both artifacts fetched and verified."
echo "Next: Phase-B-Installer-Media.command (dry run first). Phase C is your hands; read PHASE-C.md before phase B arms anything."
