#!/bin/bash
# Phase-S-Space.command — space phase (0.2.5). Dry run first.
# 0.2.5: conversion gate (Complete required, no override) and
# the resizePV completion path for the 2026-12-20 partial state
# (LV shrunk, PV unshrunk, marker bound, conversion Complete).
# See lib/space.sh header for the rig evidence and mechanism.
#
# Rig fact behind this phase (inventory 2026-12-20 02:04 EST):
# Catalina 10.15.8 boots from the internal disk, whose APFS
# container ceiling is about 60.5 GB with about 12.7 GB not
# allocated — below the 60 GB Monterey floor, and Monterey does
# not share that container. The external 1 TB disk holds two
# encrypted CoreStorage stacks, external1TB (LV about 949.5 GB on
# a PV of about 949.9 GB) and Ubuntu (LV about 49.5 GB on a PV of
# about 49.9 GB), each with an Apple_Boot booter partition, and
# no APFS partition. This phase shrinks the external1TB logical
# volume and its physical volume together by 100 GB and creates
# an APFS Monterey container/volume in the freed gap between the
# external1TB and Ubuntu physical volumes, with the single
# documented CoreStorage command
#   diskutil coreStorage resizeStack <LV-UUID> <PV-UUID> <bytes>B APFS Monterey 0b
# after typed ARM. The internal disk, the Ubuntu stack, and
# external1TB data are not written by this phase. The booter
# partitions are never written by name; diskutil may move the
# external1TB booter automatically when its PV shrinks, and
# read-back accounts for both booters. The resume marker lives in the state dir
# (~/Library/Logs/AcademyMontereyMigration/space-phase.marker),
# bound to the surgery disk by LV/PV/volume UUIDs and the hash
# of the planned resizeStack command, and its writability is
# probed in the dry run before ARM. (0.2.1 put the marker at
# the external1TB volume root; rig evidence 2026-12-20 13:44
# EST: that root is not user-writable and the failure surfaced
# only after ARM+OVERRIDE. A legacy root marker, if one ever
# exists, still guards.) The identity fingerprint (LV/PV
# identifiers and UUIDs, volume UUID,
# exact sizes, whole disks, Ubuntu stack, boot container,
# booters, internal signature, external sequence) is re-verified
# immediately before the write, and the layout is read back after
# it. Any mismatch is a STOP with exact figures; there is no
# retry loop and no second shrink. If the command itself fails
# and read-back proves nothing changed, the marker is removed and
# a re-run is allowed after an owner ruling; if anything changed,
# the marker stays and the state is partial.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
. "$RES/lib/common.sh"
mm_init S
mm_gates_basic

mm_layout_inventory
mm_layout_print
MARKER="$STATE_DIR/space-phase.marker"
LEGACY_MARKER="$EXTERNAL_MOUNT/.AcademyMontereySpace"

# --- Completion act (0.2.5): exact partial state only ---
# Entered only when detection below has verified: marker present
# and bound by UUIDs, SPACE_PHASE_STARTED recorded, LV already
# in the shrunk class, PV still unshrunk, LVG free space about
# 100 GB, no Monterey partition, layout verified, conversion
# Complete. Mechanism: diskutil coreStorage resizePV (documented
# PV shrink after LV shrink freed LVG space; partition below the
# PV changes, booter moves automatically, triplet creates the
# APFS Monterey partition in the freed gap). Not rig-proven;
# fail-closed: dry run, ARM, fingerprint + conversion re-read,
# read-back, mismatch is a partial STOP, no retry.
mm_completion_act() {
  echo "Partial space state detected: a previous phase S run shrank the external1TB logical volume to $(mm_gb_of "$EXT_LV_SIZE_BYTES") GB ($EXT_LV_SIZE_BYTES bytes) but the physical volume is still $(mm_gb_of "$EXT_PV_SIZE_BYTES") GB ($EXT_PV_SIZE_BYTES bytes), LVG free space $(mm_gb_of "$EXT_LVG_FREE_BYTES") GB ($EXT_LVG_FREE_BYTES bytes), no Monterey partition, marker bound at $MARKER. This is the recorded 2026-12-20 partial state; the completion act below finishes it. No second LV shrink will run."
  mm_gate_conversion "in the completion dry run"
  echo "Gate completion-state: PASS (marker bound to LV $EXT_LV_UUID / PV $EXT_PV_UUID / volume $EXT_UUID; LV shrunk class, PV unshrunk class, LVG free space 95-105 GB, sequence $EXT_SEQUENCE)"
  if [ "$EXT_FREE_BYTES" -lt "$SPACE_EXT_MIN_FREE_BYTES" ]; then
    mm_fail "external1TB free space is $(mm_gb_of "$EXT_FREE_BYTES") GB ($EXT_FREE_BYTES bytes by df on $EXTERNAL_MOUNT), below the ${SPACE_EXT_MIN_FREE_GB} GB required before completing phase S (staging margin). Free space on external1TB or stop; this package never deletes user data to make room. Nothing was changed."
  fi
  echo "Gate external-free: PASS ($(mm_gb_of "$EXT_FREE_BYTES") GB free on external1TB by df)"
  mm_gate_state_writable
  mm_resolve_work_dir || mm_fail "${RESOLVE_ERROR:+$RESOLVE_ERROR }No writable staging work-dir route on $EXTERNAL_MOUNT for phases A/B. Refusing completion surgery that would strand staging; this STOP is in the dry run, before ARM. Nothing was changed."
  mm_work_route_line
  mm_gate_admin "phases B and E (staged-app installs, EFI copy, installer partition, root patching), which follow this surgery"
  mm_work_dir_content_gate
  echo "Gate staging-content: PASS (staging work dir contents, if any, are MontereyMigration artifacts only; checked before surgery so staging cannot strand on a knowable content defect)"
  echo "Staging work dir for phases A/B: $WORK_DIR (route $WORK_ROUTE; created after phase A ARM, not written by phase S)"
  mm_gate_backup
  NEW_EXT_PV_BYTES=$(( EXT_PV_SIZE_BYTES - SPACE_SHRINK_BYTES ))
  mm_fingerprint
  PRE_FINGERPRINT="$FINGERPRINT"
  echo "Planned completion command (only after ARM, fingerprint and conversion re-verified immediately before):"
  echo "  diskutil coreStorage resizePV $EXT_PV_UUID ${NEW_EXT_PV_BYTES}B APFS $TARGET_VOLUME 0b"
  echo "That is: shrink the external1TB physical volume $EXT_PV_ID on external disk $EXT_WHOLE from $EXT_PV_SIZE_BYTES bytes to $NEW_EXT_PV_BYTES bytes (shrink $SPACE_SHRINK_BYTES bytes, consuming the LVG free space the earlier LV shrink created), move its booter automatically, and create an APFS partition named $TARGET_VOLUME filling the freed gap. The logical volume ($EXT_LV_SIZE_BYTES bytes) and external1TB data are not resized or written by this command. Partition alignment may make the measured PV shrink differ by a small amount; read-back requires 95-105 GB."
  echo "Mechanism uncertainty, stated plainly: resizePV is the documented verb for exactly this state (diskutil(8): a PV cannot ordinarily shrink unless the LVG has free space, e.g. by shrinking an overlying LV first; new partitions may fill the newly-freed space). It has not been run on this rig. If it errors, read-back decides: nothing changed leaves the marker and partial state intact for an owner ruling; anything changed is a partial STOP. No retry runs either way."
  echo "Expected post-state: external sequence EFI, external1TB PV (about 849.9 GB), Monterey APFS partition (about 100 GB, Monterey volume), booter, Ubuntu PV ($UBUNTU_PV_SIZE_BYTES bytes, unchanged), booter — or with the external1TB booter immediately after its PV and the Monterey partition after the booter. Either order verifies; both booters ($BOOTER_COUNT, sizes:$BOOTER_SIG) must still be accounted, Ubuntu unchanged, LV unchanged at $EXT_LV_SIZE_BYTES bytes, internal disk $INTERNAL_WHOLE unchanged, conversion still Complete."
  echo "Rollback: boot Catalina from the internal disk; Monterey volume/container deletion is a command-line owner-ruled procedure in README.md, never automated here. Never delete Ubuntu, external1TB, either booter, or the internal container."
  if ! mm_arm "run exactly: diskutil coreStorage resizePV $EXT_PV_UUID ${NEW_EXT_PV_BYTES}B APFS $TARGET_VOLUME 0b — complete phase S by shrinking the external1TB physical volume by 100 GB into the LVG free space and creating the Monterey APFS container/volume in the freed gap on external disk $EXT_WHOLE. Logical volume, internal disk, Ubuntu stack, and booters are not written by name; external1TB data is untouched."; then
    exit 0
  fi
  PRE_EXT_LV_SIZE=$EXT_LV_SIZE_BYTES; PRE_EXT_PV_SIZE=$EXT_PV_SIZE_BYTES
  PRE_UBUNTU_PV_SIZE=$UBUNTU_PV_SIZE_BYTES; PRE_UBUNTU_LV_SIZE=$UBUNTU_LV_SIZE_BYTES
  PRE_INTERNAL_SIG=$INTERNAL_SIG; PRE_BOOTER_SIG=$BOOTER_SIG
  PRE_BOOTER_COUNT=$BOOTER_COUNT; PRE_BOOT_CEILING=$BOOT_CEILING_BYTES
  PRE_EXT_UUID=$EXT_UUID; PRE_EXT_WHOLE=$EXT_WHOLE
  PRE_EXT_LV_ID=$EXT_LV_ID; PRE_EXT_PV_ID=$EXT_PV_ID
  PRE_UBUNTU_PV_ID=$UBUNTU_PV_ID; PRE_UBUNTU_LV_ID=$UBUNTU_LV_ID
  mm_layout_inventory
  [ "$LAYOUT_OK" = 1 ] || mm_fail "Layout re-read before the completion write failed: $LAYOUT_ERROR. Refusing to complete on a drifted layout. Nothing was changed."
  mm_gate_conversion "in the pre-write fingerprint re-read"
  mm_fingerprint
  [ "$FINGERPRINT" = "$PRE_FINGERPRINT" ] || mm_fail "Identity fingerprint drifted between the completion dry run and the write (was $PRE_FINGERPRINT, now $FINGERPRINT). Refusing to complete a swapped or changed stack. Nothing was changed."
  [ "$MON_COUNT" = 0 ] || mm_fail "A Monterey volume appeared between the completion dry run and the write (count $MON_COUNT). Refusing a second provision. Nothing was changed."
  [ -f "$MARKER" ] && [ ! -L "$MARKER" ] || mm_fail "Space-phase marker vanished or became a symlink before the completion write. Refusing. Nothing was changed."
  [ "$EXT_LOCATION" = "External" ] || mm_fail "external1TB Device Location drifted to '${EXT_LOCATION:-unknown}' before the completion write. Nothing was changed."
  [ "$EXT_FREE_BYTES" -ge "$SPACE_EXT_MIN_FREE_BYTES" ] || mm_fail "external1TB free space fell to $(mm_gb_of "$EXT_FREE_BYTES") GB ($EXT_FREE_BYTES bytes by df) before the completion write, below the ${SPACE_EXT_MIN_FREE_GB} GB required. Refusing. Nothing was changed."
  echo "Gate fingerprint: PASS (LV $EXT_LV_ID/$EXT_LV_UUID, PV $EXT_PV_ID/$EXT_PV_UUID, volume UUID $EXT_UUID, exact sizes, LVG free space, conversion Complete, Ubuntu stack, boot container, booters, internal signature, and sequence unchanged immediately before write; free space re-verified)"
  PLANNED_CMD="diskutil coreStorage resizePV $EXT_PV_UUID ${NEW_EXT_PV_BYTES}B APFS $TARGET_VOLUME 0b"
  PLANNED_CMD_SHA256=$(printf '%s' "$PLANNED_CMD" | shasum -a 256 | awk '{print $1}')
  echo "completion $(date) version=$MM_VERSION ext_lv=$EXT_LV_ID ext_lv_uuid=$EXT_LV_UUID ext_pv=$EXT_PV_ID ext_pv_uuid=$EXT_PV_UUID ext_vol_uuid=$EXT_UUID ext_whole=$EXT_WHOLE lv_bytes=$PRE_EXT_LV_SIZE orig_pv_bytes=$PRE_EXT_PV_SIZE new_pv_bytes=$NEW_EXT_PV_BYTES planned_cmd_sha256=$PLANNED_CMD_SHA256 planned_cmd=\"$PLANNED_CMD\"" >> "$MARKER" || mm_fail "Cannot append completion record to marker at $MARKER (probed writable in the dry run). Refusing completion surgery without a resume guard. Nothing was changed."
  echo "Gate marker: PASS (completion record appended to $MARKER, bound to LV $EXT_LV_UUID, PV $EXT_PV_UUID, volume $EXT_UUID, planned-command SHA-256 $PLANNED_CMD_SHA256)"
  mm_state "SPACE_COMPLETION_STARTED ext_lv=$EXT_LV_ID ext_lv_uuid=$EXT_LV_UUID ext_pv=$EXT_PV_ID ext_pv_uuid=$EXT_PV_UUID ext_whole=$EXT_WHOLE lv_bytes=$PRE_EXT_LV_SIZE orig_pv_bytes=$PRE_EXT_PV_SIZE new_pv_bytes=$NEW_EXT_PV_BYTES"
  echo "PARTITION SURGERY: completing phase S — shrinking external1TB PV by ${SPACE_SHRINK_GB} GB and creating the Monterey APFS container in the freed gap ..."
  RESIZE_OK=1
  if ! diskutil coreStorage resizePV "$EXT_PV_UUID" "${NEW_EXT_PV_BYTES}B" APFS "$TARGET_VOLUME" 0b; then
    RESIZE_OK=0
    echo "diskutil coreStorage resizePV reported failure. Reading the layout back before any verdict; no retry will run."
  fi
  echo "Reading the layout back ..."
  mm_layout_inventory
  mm_layout_print
  if [ "$RESIZE_OK" = 0 ]; then
    if [ "$LAYOUT_OK" = 1 ] && [ "$MON_COUNT" = 0 ] && \
       [ "$EXT_LV_SIZE_BYTES" = "$PRE_EXT_LV_SIZE" ] && \
       [ "$EXT_PV_SIZE_BYTES" = "$PRE_EXT_PV_SIZE" ] && \
       [ "$UBUNTU_PV_SIZE_BYTES" = "$PRE_UBUNTU_PV_SIZE" ] && \
       [ "$INTERNAL_SIG" = "$PRE_INTERNAL_SIG" ]; then
      mm_state "SPACE_COMPLETION_FAILED_NO_CHANGE ext_lv=$EXT_LV_ID lv_bytes=$PRE_EXT_LV_SIZE ext_pv_bytes=$PRE_EXT_PV_SIZE marker=$MARKER"
      mm_fail "diskutil coreStorage resizePV failed, and read-back proves nothing changed (external1TB LV $EXT_LV_SIZE_BYTES bytes, PV $EXT_PV_SIZE_BYTES bytes, no Monterey volume, Ubuntu and internal unchanged). Marker and partial state left intact; completion may be re-attempted only after an owner ruling on the failure above. No retry ran."
    fi
    mm_state "SPACE_PHASE_PARTIAL reason=resizePV-failed ext_lv_bytes=${EXT_LV_SIZE_BYTES:-unknown} ext_pv_bytes=${EXT_PV_SIZE_BYTES:-unknown} monterey_count=$MON_COUNT layout_ok=$LAYOUT_OK marker=$MARKER"
    mm_fail "diskutil coreStorage resizePV failed and read-back cannot prove nothing changed (layout ok=$LAYOUT_OK, error: ${LAYOUT_ERROR:-none}, Monterey count $MON_COUNT). STOP — no retry, no second shrink, no further changes. Marker left at $MARKER; inspect with: diskutil list, diskutil apfs list, diskutil coreStorage list. Boot Catalina from the internal disk as usual and report these lines exactly."
  fi
  if [ "$LAYOUT_OK" != 1 ]; then
    mm_state "SPACE_PHASE_PARTIAL reason=completion-readback-layout-unreadable error=$LAYOUT_ERROR"
    mm_fail "Read-back after completion surgery cannot verify the layout: $LAYOUT_ERROR. Order seen: ${ORDER_LINE:-unreadable}. STOP — no retry, no second shrink. Marker left at $MARKER. Report these lines exactly."
  fi
  SHRUNK_PV_BYTES=$(( PRE_EXT_PV_SIZE - EXT_PV_SIZE_BYTES ))
  SHRUNK_PV_GB=$(mm_gb_of "$SHRUNK_PV_BYTES")
  READBACK_FAIL=""
  [ "$SHRUNK_PV_GB" -ge 95 ] && [ "$SHRUNK_PV_GB" -le 105 ] || READBACK_FAIL="$READBACK_FAIL external1TB PV shrunk by ${SHRUNK_PV_GB} GB ($SHRUNK_PV_BYTES bytes), expected 95-105 GB;"
  [ "$EXT_LV_SIZE_BYTES" = "$PRE_EXT_LV_SIZE" ] || READBACK_FAIL="$READBACK_FAIL external1TB LV size is $EXT_LV_SIZE_BYTES bytes, expected unchanged $PRE_EXT_LV_SIZE bytes;"
  [ "$EXT_UUID" = "$PRE_EXT_UUID" ] || READBACK_FAIL="$READBACK_FAIL external1TB volume UUID is ${EXT_UUID:-unknown}, expected unchanged $PRE_EXT_UUID;"
  [ "$EXT_LV_UUID" = "$(mm_marker_field "$MARKER" ext_lv_uuid)" ] && [ "$EXT_PV_UUID" = "$(mm_marker_field "$MARKER" ext_pv_uuid)" ] || READBACK_FAIL="$READBACK_FAIL external1TB LV/PV UUIDs are $EXT_LV_UUID/$EXT_PV_UUID, expected the marker-bound pair;"
  [ "$EXT_WHOLE" = "$PRE_EXT_WHOLE" ] || READBACK_FAIL="$READBACK_FAIL external1TB stack is on $EXT_WHOLE, expected unchanged external disk $PRE_EXT_WHOLE;"
  [ "$EXT_CONVERSION_STATUS" = "Complete" ] || READBACK_FAIL="$READBACK_FAIL external1TB conversion status is '${EXT_CONVERSION_STATUS:-unreadable}', expected Complete;"
  [ "$UBUNTU_PV_SIZE_BYTES" = "$PRE_UBUNTU_PV_SIZE" ] || READBACK_FAIL="$READBACK_FAIL Ubuntu PV size is $UBUNTU_PV_SIZE_BYTES bytes, expected unchanged $PRE_UBUNTU_PV_SIZE bytes;"
  [ "$UBUNTU_LV_SIZE_BYTES" = "$PRE_UBUNTU_LV_SIZE" ] || READBACK_FAIL="$READBACK_FAIL Ubuntu LV size is $UBUNTU_LV_SIZE_BYTES bytes, expected unchanged $PRE_UBUNTU_LV_SIZE bytes;"
  [ "$BOOTER_COUNT" = "$PRE_BOOTER_COUNT" ] && [ "$BOOTER_SIG" = "$PRE_BOOTER_SIG" ] || READBACK_FAIL="$READBACK_FAIL booter partitions are count $BOOTER_COUNT sizes:$BOOTER_SIG, expected count $PRE_BOOTER_COUNT sizes:$PRE_BOOTER_SIG;"
  [ "$BOOT_CEILING_BYTES" = "$PRE_BOOT_CEILING" ] || READBACK_FAIL="$READBACK_FAIL internal boot container ceiling is $BOOT_CEILING_BYTES bytes, expected unchanged $PRE_BOOT_CEILING bytes;"
  [ "$MON_ROUTE" = "own-container" ] && [ "$MON_COUNT" = 1 ] || READBACK_FAIL="$READBACK_FAIL Monterey route is $MON_ROUTE (count $MON_COUNT), expected one volume in its own new external container;"
  if [ "$MON_ROUTE" = "own-container" ]; then
    mm_monterey_position_ok || READBACK_FAIL="$READBACK_FAIL post-state sequence is '$EXT_SEQUENCE', expected the Monterey APFS partition between the external1TB and Ubuntu physical volumes with both booters accounted;"
    MON_CEIL_GB=$(mm_gb_of "$MON_CEILING_BYTES")
    [ "$MON_CEIL_GB" -ge 90 ] && [ "$MON_CEIL_GB" -le 110 ] || READBACK_FAIL="$READBACK_FAIL Monterey container ceiling is ${MON_CEIL_GB} GB ($MON_CEILING_BYTES bytes), expected about 100 GB;"
    [ "$MON_FREE_BYTES" -ge $(( MIN_FREE_GB * 1000000000 )) ] || READBACK_FAIL="$READBACK_FAIL Monterey container free space is $(mm_gb_of "$MON_FREE_BYTES") GB ($MON_FREE_BYTES bytes), below the ${MIN_FREE_GB} GB floor (expected about 100 GB);"
  fi
  echo "Read-back identifiers (renumbering after partition insertion is accepted; identity above is by type, name, UUID, exact size, and sequence): external1TB LV $PRE_EXT_LV_ID -> $EXT_LV_ID, PV $PRE_EXT_PV_ID -> $EXT_PV_ID, Ubuntu LV $PRE_UBUNTU_LV_ID -> $UBUNTU_LV_ID, PV $PRE_UBUNTU_PV_ID -> $UBUNTU_PV_ID, Monterey container ${MON_CONTAINER:-none} volume ${MON_VOLUME_ID:-none}."
  [ "$INTERNAL_SIG" = "$PRE_INTERNAL_SIG" ] || READBACK_FAIL="$READBACK_FAIL internal disk partition signature changed (was:$PRE_INTERNAL_SIG now:$INTERNAL_SIG);"
  if [ -n "$READBACK_FAIL" ]; then
    mm_state "SPACE_PHASE_PARTIAL reason=completion-readback-mismatch ext_lv_bytes=$EXT_LV_SIZE_BYTES ext_pv_bytes=$EXT_PV_SIZE_BYTES shrunk_pv_bytes=$SHRUNK_PV_BYTES ubuntu_pv=$UBUNTU_PV_ID/$UBUNTU_PV_SIZE_BYTES monterey_route=$MON_ROUTE monterey_container=${MON_CONTAINER:-none} monterey_free_bytes=$MON_FREE_BYTES sequence=$EXT_SEQUENCE"
    mm_fail "Read-back mismatch after completion surgery:$READBACK_FAIL STOP — no retry, no second shrink, no further changes. Marker left at $MARKER. State file records the partial state honestly; boot Catalina from the internal disk as usual and report these lines exactly."
  fi
  rm -f "$MARKER"
  mm_state "SPACE_PHASE_COMPLETED completion=resizePV ext_lv=$EXT_LV_ID ext_lv_bytes=$EXT_LV_SIZE_BYTES ext_pv=$EXT_PV_ID ext_pv_bytes=$EXT_PV_SIZE_BYTES shrunk_pv_bytes=$SHRUNK_PV_BYTES monterey_container=$MON_CONTAINER monterey_volume=$MON_VOLUME_ID monterey_free_bytes=$MON_FREE_BYTES boot_container=$BOOT_CONTAINER ubuntu_pv=$UBUNTU_PV_ID sequence=$EXT_SEQUENCE"
  echo "Gate space-readback: PASS (external1TB PV shrunk ${SHRUNK_PV_GB} GB by completion resizePV; LV unchanged at $EXT_LV_SIZE_BYTES bytes; Monterey container $MON_CONTAINER with $(mm_gb_of "$MON_FREE_BYTES") GB free between the external1TB and Ubuntu physical volumes; Ubuntu stack, both booters, and the internal disk unchanged; conversion Complete; identifiers as reported above)"
  echo "Phase S resolved: Monterey volume $MON_VOLUME_ID provisioned in its own external container $MON_CONTAINER."
  echo "Next: phase A (fetch and verify), then phase B. Phase B will reuse this Monterey volume and will not add a second one."
  exit 0
}


# --- Already provisioned / ambiguous Monterey states ---
if [ "$MON_COUNT" -gt 1 ]; then
  mm_fail "Found $MON_COUNT volumes named '$TARGET_VOLUME'. Ambiguous — refusing to shrink anything. Nothing was changed."
fi
if [ "$MON_ROUTE" = "internal-container" ]; then
  mm_fail "A Monterey volume ($MON_VOLUME_ID) already exists in the internal Catalina container $BOOT_CONTAINER. Phase S installs Monterey only in its own external container and will not shrink external1TB beside an internal-container volume. Nothing was changed."
fi
if [ "$MON_ROUTE" = "ambiguous" ]; then
  mm_fail "Monterey state is ambiguous (count $MON_COUNT, container ${MON_CONTAINER:-unknown}, physical store ${MON_PHYS_ID:-unknown}, layout: ${LAYOUT_ERROR:-unverified}). Refusing to shrink anything. Nothing was changed."
fi
if [ "$MON_ROUTE" = "own-container" ]; then
  if [ "$LAYOUT_OK" != 1 ]; then
    mm_fail "Monterey container $MON_CONTAINER exists but the rig layout cannot be verified: $LAYOUT_ERROR. Order seen: ${ORDER_LINE:-unreadable}. Refusing to call this provisioned or to shrink anything. Nothing was changed."
  fi
  mm_monterey_position_ok || mm_fail "Monterey container $MON_CONTAINER exists but is not in the recorded position between the external1TB and Ubuntu physical volumes. Sequence seen: $EXT_SEQUENCE. Refusing to call this provisioned or to shrink anything. Nothing was changed."
  if [ "$MON_FREE_BYTES" -ge $(( MIN_FREE_GB * 1000000000 )) ]; then
    echo "Already provisioned: Monterey volume $MON_VOLUME_ID in its own external container $MON_CONTAINER with $(mm_gb_of "$MON_FREE_BYTES") GB free ($MON_FREE_BYTES bytes), at or above the ${MIN_FREE_GB} GB floor, between the external1TB and Ubuntu physical volumes. Space phase is complete; no shrink will run again. Next: phase A, then phase B."
    if [ -e "$MARKER" ] || [ -L "$MARKER" ] || [ -e "$LEGACY_MARKER" ] || [ -L "$LEGACY_MARKER" ] || { mm_space_state_partial && ! mm_space_state_completed; }; then
      rm -f "$MARKER" 2>/dev/null; rm -f "$LEGACY_MARKER" 2>/dev/null
      if [ -e "$MARKER" ] || [ -L "$MARKER" ] || [ -e "$LEGACY_MARKER" ] || [ -L "$LEGACY_MARKER" ]; then
        echo "Reconciled: completion recorded from the verified provisioned layout; no shrink ran. A stale marker could not be removed (state marker present: $([ -f "$MARKER" ] && echo yes || echo no); legacy root marker present: $([ -f "$LEGACY_MARKER" ] && echo yes || echo no)) — it does not block the provisioned state, but report it."
      else
        echo "Reconciled: stale space-phase marker removed and completion recorded from the verified provisioned layout; no shrink ran."
      fi
      mm_state "SPACE_PHASE_COMPLETED reconciled=already-provisioned-rerun ext_lv=$EXT_LV_ID ext_lv_bytes=$EXT_LV_SIZE_BYTES ext_pv=$EXT_PV_ID monterey_container=$MON_CONTAINER monterey_volume=$MON_VOLUME_ID monterey_free_bytes=$MON_FREE_BYTES boot_container=$BOOT_CONTAINER ubuntu_pv=$UBUNTU_PV_ID"
    fi
    mm_state "SPACE_PHASE_ALREADY_PROVISIONED container=$MON_CONTAINER volume=$MON_VOLUME_ID free_bytes=$MON_FREE_BYTES"
    exit 0
  fi
  mm_fail "Monterey container $MON_CONTAINER exists but shows only $(mm_gb_of "$MON_FREE_BYTES") GB free ($MON_FREE_BYTES bytes), below the ${MIN_FREE_GB} GB floor. Phase S will not shrink external1TB a second time; freeing space is an owner ruling. Nothing was changed."
fi

# --- Layout must verify completely before any plan ---
if [ "$LAYOUT_OK" != 1 ]; then
  mm_fail "Rig layout cannot be verified: $LAYOUT_ERROR. Phase S requires the recorded rig layout (Catalina internal in an about 60.5 GB container; external EFI, external1TB CoreStorage stack, booter, Ubuntu CoreStorage stack, booter, in that on-disk order) and refuses to guess. Nothing was changed."
fi
echo "Gate layout: PASS (external sequence $EXT_SEQUENCE; internal sequence verified; Ubuntu stack and both booters accounted)"
echo "Gate boot-container: PASS (Catalina boots from internal container $BOOT_CONTAINER, physical store $BOOT_PHYS_ID on internal disk $INTERNAL_WHOLE, $(mm_gb_of "$BOOT_FREE_BYTES") GB not allocated)"
[ "$EXT_LOCATION" = "External" ] || mm_fail "external1TB reports Device Location '${EXT_LOCATION:-unknown}', not External. Refusing. Nothing was changed."
case "$EXT_FS" in
  *HFS+*) : ;;
  *) mm_fail "external1TB filesystem is '${EXT_FS:-unknown}', not Journaled HFS+. This phase never erases or converts a volume. Nothing was changed." ;;
esac
[ "$EXT_WHOLE" != "$INTERNAL_WHOLE" ] || mm_fail "external1TB is on the internal disk $INTERNAL_WHOLE. Refusing. Nothing was changed."
echo "Gate external-disk: PASS ($EXT_WHOLE is the external physical disk, is not the internal disk $INTERNAL_WHOLE, and holds both CoreStorage stacks)"
echo "Gate ubuntu-present: PASS (Ubuntu LV $UBUNTU_LV_ID on PV $UBUNTU_PV_ID, $(mm_gb_of "$UBUNTU_PV_SIZE_BYTES") GB PV, exactly once; never touched)"

# --- Completion detection (0.2.5): exact partial state ---
# Marker bound + SPACE_PHASE_STARTED + LV shrunk class + PV
# unshrunk class + LVG free 95-105 GB + no Monterey partition.
# Any near-miss falls through to the no-second-shrink guards
# below, which STOP. Conversion is gated inside the completion
# act dry run, before ARM is offered.
if [ "$MON_COUNT" = 0 ] && [ -f "$MARKER" ] && [ ! -L "$MARKER" ] && \
   [ -f "$STATE" ] && grep -q "SPACE_PHASE_STARTED" "$STATE" 2>/dev/null && \
   ! mm_space_state_completed; then
  _m_lv_uuid=$(mm_marker_field "$MARKER" ext_lv_uuid)
  _m_pv_uuid=$(mm_marker_field "$MARKER" ext_pv_uuid)
  _m_vol_uuid=$(mm_marker_field "$MARKER" ext_vol_uuid)
  _m_orig_lv=$(mm_marker_field "$MARKER" orig_lv_bytes)
  _m_orig_pv=$(mm_marker_field "$MARKER" orig_pv_bytes)
  case "${_m_orig_lv:-}" in ''|*[!0-9]*) _m_expected_lv=0 ;; *) _m_expected_lv=$(( _m_orig_lv - SPACE_SHRINK_BYTES )) ;; esac
  _lv_gb=$(mm_gb_of "$EXT_LV_SIZE_BYTES"); _pv_gb=$(mm_gb_of "$EXT_PV_SIZE_BYTES")
  _lvg_free_gb=$(mm_gb_of "$EXT_LVG_FREE_BYTES")
  if [ "$_m_lv_uuid" = "$EXT_LV_UUID" ] && [ "$_m_pv_uuid" = "$EXT_PV_UUID" ] && \
     [ "$_m_vol_uuid" = "$EXT_UUID" ] && \
     mm_within_bytes "$_m_expected_lv" "$EXT_LV_SIZE_BYTES" 2000000000 && \
     mm_within_bytes "${_m_orig_pv:-0}" "$EXT_PV_SIZE_BYTES" 2000000000 && \
     [ "$_lv_gb" -ge 800 ] && [ "$_lv_gb" -le 900 ] && \
     [ "$_pv_gb" -ge 900 ] && [ "$_pv_gb" -le 1000 ] && \
     [ "$_lvg_free_gb" -ge 95 ] && [ "$_lvg_free_gb" -le 105 ]; then
    mm_completion_act
  fi
fi

# --- Conversion gate (0.2.5), dry run, before ARM ---
mm_gate_conversion "in the phase S dry run"

# --- No-second-shrink guards ---
if mm_space_state_completed; then
  mm_fail "State file records SPACE_PHASE_COMPLETED but no Monterey container is visible now. Refusing a second shrink; the layout needs owner inspection (diskutil list; diskutil apfs list; diskutil coreStorage list). Nothing was changed."
fi
if [ -e "$MARKER" ] || [ -L "$MARKER" ] || [ -e "$LEGACY_MARKER" ] || [ -L "$LEGACY_MARKER" ]; then
  mm_fail "Space-phase marker exists ($MARKER or legacy $LEGACY_MARKER) but no Monterey container is present — a previous run stopped mid-surgery. Refusing a second shrink; inspect with: diskutil list, diskutil apfs list, and diskutil coreStorage list. Nothing was changed."
fi

# --- Recorded size classes ---
# external1TB is unshrunk on the recorded rig: LV about 949.5 GB,
# PV about 949.9 GB. An LV already in the about 849.5 GB class
# without a Monterey container has likely been shrunk before;
# refuse a second shrink even if state and marker are gone.
EXT_LV_GB=$(mm_gb_of "$EXT_LV_SIZE_BYTES")
EXT_PV_GB=$(mm_gb_of "$EXT_PV_SIZE_BYTES")
if [ "$EXT_LV_GB" -ge 800 ] && [ "$EXT_LV_GB" -le 900 ]; then
  mm_fail "external1TB logical volume is ${EXT_LV_GB} GB ($EXT_LV_SIZE_BYTES bytes), already in the about 849.5 GB shrunk class, but no Monterey container is provisioned. It may already have been shrunk; refusing a second shrink. Nothing was changed."
fi
if [ "$EXT_LV_GB" -lt 900 ] || [ "$EXT_LV_GB" -gt 1000 ] || \
   [ "$EXT_PV_GB" -lt 900 ] || [ "$EXT_PV_GB" -gt 1000 ]; then
  mm_fail "external1TB is LV ${EXT_LV_GB} GB ($EXT_LV_SIZE_BYTES bytes) on PV ${EXT_PV_GB} GB ($EXT_PV_SIZE_BYTES bytes), outside the recorded unshrunk class (LV about 949.5 GB, PV about 949.9 GB). This is not the recorded rig layout. Refusing. Nothing was changed."
fi
UBUNTU_PV_GB=$(mm_gb_of "$UBUNTU_PV_SIZE_BYTES")
if [ "$UBUNTU_PV_GB" -lt 40 ] || [ "$UBUNTU_PV_GB" -gt 60 ]; then
  mm_fail "Ubuntu physical volume is ${UBUNTU_PV_GB} GB ($UBUNTU_PV_SIZE_BYTES bytes), outside the recorded about 49.9 GB class. Refusing. Nothing was changed."
fi
[ -n "$EXT_UUID" ] || mm_fail "external1TB volume UUID is unreadable; the identity fingerprint would be incomplete. Refusing. Nothing was changed."
[ -n "$EXT_LV_UUID" ] && [ -n "$EXT_PV_UUID" ] || mm_fail "external1TB LV or PV UUID is unreadable; the resizeStack command cannot be formed exactly. Refusing. Nothing was changed."
echo "Gate size-class: PASS (external1TB LV ${EXT_LV_GB} GB on PV ${EXT_PV_GB} GB in the recorded unshrunk class; Ubuntu PV ${UBUNTU_PV_GB} GB; UUIDs readable)"

# --- external1TB free-space gate (df on its mount) ---
if [ "$EXT_FREE_BYTES" -lt "$SPACE_EXT_MIN_FREE_BYTES" ]; then
  mm_fail "external1TB free space is $(mm_gb_of "$EXT_FREE_BYTES") GB ($EXT_FREE_BYTES bytes by df on $EXTERNAL_MOUNT), below the ${SPACE_EXT_MIN_FREE_GB} GB required before shrinking it by ${SPACE_SHRINK_GB} GB. The floor is the ${SPACE_SHRINK_GB} GB shrink plus a 50 GB margin so external1TB keeps at least 50 GB free afterward, which also covers staging; a near-full HFS+ volume resizes badly. Free space on external1TB or stop; this package never deletes user data to make room. Nothing was changed."
fi
echo "Gate external-free: PASS ($(mm_gb_of "$EXT_FREE_BYTES") GB free on external1TB by df; shrink ${SPACE_SHRINK_GB} GB leaves at least 50 GB free there)"

# --- Writability probes, dry run, before ARM (0.2.2) ---
# Marker/state writability and a viable staging route for
# phases A/B are knowable now; both STOP here, never after
# ARM+OVERRIDE and never after disk surgery.
mm_gate_state_writable
mm_resolve_work_dir || mm_fail "${RESOLVE_ERROR:+$RESOLVE_ERROR }No writable staging work-dir route on $EXTERNAL_MOUNT for phases A/B (volume root not user-writable, no writable Academy folder, current account not admin for sudo-create). Refusing disk surgery that would strand staging; this STOP is in the dry run, before ARM. Nothing was changed."
mm_work_route_line
mm_gate_admin "phases B and E (staged-app installs, EFI copy, installer partition, root patching), which follow this surgery"
mm_work_dir_content_gate
echo "Gate staging-content: PASS (staging work dir contents, if any, are MontereyMigration artifacts only; checked before surgery so staging cannot strand on a knowable content defect)"
echo "Staging work dir for phases A/B: $WORK_DIR (route $WORK_ROUTE; created after phase A ARM, not written by phase S)"

mm_gate_backup

# --- Dry-run plan: exact command, byte sizes, expected post-state ---
NEW_EXT_LV_BYTES=$(( EXT_LV_SIZE_BYTES - SPACE_SHRINK_BYTES ))
mm_fingerprint
PRE_FINGERPRINT="$FINGERPRINT"
echo "Planned command (only after ARM, fingerprint re-verified immediately before):"
echo "  diskutil coreStorage resizeStack $EXT_LV_UUID $EXT_PV_UUID ${NEW_EXT_LV_BYTES}B APFS $TARGET_VOLUME 0b"
echo "That is: shrink the external1TB logical volume $EXT_LV_ID from $EXT_LV_SIZE_BYTES bytes to $NEW_EXT_LV_BYTES bytes (shrink $SPACE_SHRINK_BYTES bytes), shrink its physical volume $EXT_PV_ID on external disk $EXT_WHOLE by the same amount in the same operation, and create an APFS partition named $TARGET_VOLUME filling the freed gap. The size argument is the new LV size; partition alignment may make the measured shrink differ by a small amount, and read-back requires 95-105 GB."
echo "Expected post-state: external sequence EFI, external1TB PV (about 849.9 GB), Monterey APFS partition (about 100 GB, Monterey volume), booter, Ubuntu PV ($UBUNTU_PV_SIZE_BYTES bytes, unchanged), booter — or with the external1TB booter immediately after its PV and the Monterey partition after the booter, because diskutil moves the associated booter automatically. Either order verifies; both booters ($BOOTER_COUNT, sizes:$BOOTER_SIG) must still be accounted, Ubuntu must be unchanged in size and after the Monterey partition, and the internal disk $INTERNAL_WHOLE must be unchanged."
echo "Rollback: boot Catalina from the internal disk; Monterey volume/container deletion is a command-line owner-ruled procedure in README.md, never automated here. Never delete Ubuntu, external1TB, either booter, or the internal container. Deleting the Monterey container does not grow external1TB back."
echo "The internal Catalina container, the Ubuntu stack, and external1TB data is not written; the resume marker is written in the state dir, bound by UUIDs and planned-command hash. No other resize, erase, or delete command runs in this phase."

if ! mm_arm "run exactly: diskutil coreStorage resizeStack $EXT_LV_UUID $EXT_PV_UUID ${NEW_EXT_LV_BYTES}B APFS $TARGET_VOLUME 0b — shrink external1TB LV+PV by 100 GB and create the Monterey APFS container/volume in the freed gap on external disk $EXT_WHOLE. Internal disk, Ubuntu stack, and booters are not written by name; external1TB data is untouched; the resume marker goes in the state dir."; then
  exit 0
fi

# --- Fingerprint re-verification immediately before the write ---
PRE_EXT_LV_SIZE=$EXT_LV_SIZE_BYTES; PRE_EXT_PV_SIZE=$EXT_PV_SIZE_BYTES
PRE_UBUNTU_PV_SIZE=$UBUNTU_PV_SIZE_BYTES; PRE_UBUNTU_LV_SIZE=$UBUNTU_LV_SIZE_BYTES
PRE_INTERNAL_SIG=$INTERNAL_SIG; PRE_BOOTER_SIG=$BOOTER_SIG
PRE_BOOTER_COUNT=$BOOTER_COUNT; PRE_BOOT_CEILING=$BOOT_CEILING_BYTES
PRE_EXT_UUID=$EXT_UUID; PRE_EXT_WHOLE=$EXT_WHOLE
PRE_EXT_LV_ID=$EXT_LV_ID; PRE_EXT_PV_ID=$EXT_PV_ID
PRE_UBUNTU_PV_ID=$UBUNTU_PV_ID; PRE_UBUNTU_LV_ID=$UBUNTU_LV_ID
mm_layout_inventory
[ "$LAYOUT_OK" = 1 ] || mm_fail "Layout re-read before the write failed: $LAYOUT_ERROR. Refusing to shrink on a drifted layout. Nothing was changed."
mm_gate_conversion "in the pre-write fingerprint re-read"
mm_fingerprint
[ "$FINGERPRINT" = "$PRE_FINGERPRINT" ] || mm_fail "Identity fingerprint drifted between the dry run and the write (was $PRE_FINGERPRINT, now $FINGERPRINT). Refusing to shrink a swapped or changed stack. Nothing was changed."
[ "$MON_COUNT" = 0 ] || mm_fail "A Monterey volume appeared between the dry run and the write (count $MON_COUNT). Refusing a second provision. Nothing was changed."
if mm_space_state_completed || [ -e "$MARKER" ] || [ -L "$MARKER" ] || [ -e "$LEGACY_MARKER" ] || [ -L "$LEGACY_MARKER" ]; then
  mm_fail "Space phase already recorded or marked before the write. Refusing a second shrink. Nothing was changed."
fi
[ "$EXT_LOCATION" = "External" ] || mm_fail "external1TB Device Location drifted to '${EXT_LOCATION:-unknown}' before the write. Nothing was changed."
[ "$EXT_FREE_BYTES" -ge "$SPACE_EXT_MIN_FREE_BYTES" ] || mm_fail "external1TB free space fell to $(mm_gb_of "$EXT_FREE_BYTES") GB ($EXT_FREE_BYTES bytes by df) before the write, below the ${SPACE_EXT_MIN_FREE_GB} GB required. Refusing to shrink. Nothing was changed."
echo "Gate fingerprint: PASS (LV $EXT_LV_ID/$EXT_LV_UUID, PV $EXT_PV_ID/$EXT_PV_UUID, volume UUID $EXT_UUID, exact sizes, Ubuntu stack, boot container, booters, internal signature, and sequence unchanged immediately before write; free space re-verified)"

[ ! -L "$MARKER" ] || mm_fail "Space-phase marker path $MARKER is a symlink. Refusing to write through it. Nothing was changed."
PLANNED_CMD="diskutil coreStorage resizeStack $EXT_LV_UUID $EXT_PV_UUID ${NEW_EXT_LV_BYTES}B APFS $TARGET_VOLUME 0b"
PLANNED_CMD_SHA256=$(printf '%s' "$PLANNED_CMD" | shasum -a 256 | awk '{print $1}')
echo "started $(date) version=$MM_VERSION ext_lv=$EXT_LV_ID ext_lv_uuid=$EXT_LV_UUID ext_pv=$EXT_PV_ID ext_pv_uuid=$EXT_PV_UUID ext_vol_uuid=$EXT_UUID ext_whole=$EXT_WHOLE orig_lv_bytes=$PRE_EXT_LV_SIZE orig_pv_bytes=$PRE_EXT_PV_SIZE new_lv_bytes=$NEW_EXT_LV_BYTES planned_cmd_sha256=$PLANNED_CMD_SHA256 planned_cmd=\"$PLANNED_CMD\"" > "$MARKER" || mm_fail "Cannot write space-phase marker at $MARKER (probed writable in the dry run; the volume changed under the run). Refusing surgery without a resume guard. Nothing was changed."
echo "Gate marker: PASS (resume marker written at $MARKER, bound to LV $EXT_LV_UUID, PV $EXT_PV_UUID, volume $EXT_UUID, planned-command SHA-256 $PLANNED_CMD_SHA256)"
mm_state "SPACE_PHASE_STARTED ext_lv=$EXT_LV_ID ext_lv_uuid=$EXT_LV_UUID ext_pv=$EXT_PV_ID ext_pv_uuid=$EXT_PV_UUID ext_whole=$EXT_WHOLE orig_lv_bytes=$PRE_EXT_LV_SIZE new_lv_bytes=$NEW_EXT_LV_BYTES"

# --- The single surgery command. No sudo, following the Catalina
# resize precedent (ownership of the affected disk is required);
# a failure is read back below and never retried automatically. ---
echo "PARTITION SURGERY: shrinking external1TB LV+PV by ${SPACE_SHRINK_GB} GB and creating the Monterey APFS container in the freed gap ..."
RESIZE_OK=1
if ! diskutil coreStorage resizeStack "$EXT_LV_UUID" "$EXT_PV_UUID" "${NEW_EXT_LV_BYTES}B" APFS "$TARGET_VOLUME" 0b; then
  RESIZE_OK=0
  echo "diskutil coreStorage resizeStack reported failure. Reading the layout back before any verdict; no retry will run."
fi
echo "Reading the layout back ..."
mm_layout_inventory
mm_layout_print
if [ "$RESIZE_OK" = 0 ]; then
  # Failure verdict by read-back substance: nothing changed means
  # the marker comes off and a re-run is allowed after an owner
  # ruling; anything changed or unreadable is partial, marker left.
  if [ "$LAYOUT_OK" = 1 ] && [ "$MON_COUNT" = 0 ] && \
     [ "$EXT_LV_SIZE_BYTES" = "$PRE_EXT_LV_SIZE" ] && \
     [ "$EXT_PV_SIZE_BYTES" = "$PRE_EXT_PV_SIZE" ] && \
     [ "$UBUNTU_PV_SIZE_BYTES" = "$PRE_UBUNTU_PV_SIZE" ] && \
     [ "$INTERNAL_SIG" = "$PRE_INTERNAL_SIG" ]; then
    rm -f "$MARKER"
    mm_state "SPACE_PHASE_FAILED_NO_CHANGE ext_lv=$EXT_LV_ID orig_lv_bytes=$PRE_EXT_LV_SIZE"
    mm_fail "diskutil coreStorage resizeStack failed, and read-back proves nothing changed (external1TB LV $EXT_LV_SIZE_BYTES bytes, PV $EXT_PV_SIZE_BYTES bytes, no Monterey volume, Ubuntu and internal unchanged). Marker removed; a re-run is allowed only after an owner ruling on the failure above. No retry ran."
  fi
  mm_state "SPACE_PHASE_PARTIAL reason=resizeStack-failed ext_lv_bytes=${EXT_LV_SIZE_BYTES:-unknown} ext_pv_bytes=${EXT_PV_SIZE_BYTES:-unknown} monterey_count=$MON_COUNT layout_ok=$LAYOUT_OK marker=$MARKER"
  mm_fail "diskutil coreStorage resizeStack failed and read-back cannot prove nothing changed (layout ok=$LAYOUT_OK, error: ${LAYOUT_ERROR:-none}, Monterey count $MON_COUNT). STOP — no retry, no second shrink, no further changes. Marker left at $MARKER; inspect with: diskutil list, diskutil apfs list, diskutil coreStorage list. Boot Catalina from the internal disk as usual and report these lines exactly."
fi

# --- Post-surgery read-back gates, identity by substance ---
if [ "$LAYOUT_OK" != 1 ]; then
  mm_state "SPACE_PHASE_PARTIAL reason=readback-layout-unreadable error=$LAYOUT_ERROR"
  mm_fail "Read-back after surgery cannot verify the layout: $LAYOUT_ERROR. Order seen: ${ORDER_LINE:-unreadable}. STOP — no retry, no second shrink. Marker left at $MARKER. Report these lines exactly."
fi
SHRUNK_LV_BYTES=$(( PRE_EXT_LV_SIZE - EXT_LV_SIZE_BYTES ))
SHRUNK_LV_GB=$(mm_gb_of "$SHRUNK_LV_BYTES")
SHRUNK_PV_BYTES=$(( PRE_EXT_PV_SIZE - EXT_PV_SIZE_BYTES ))
SHRUNK_PV_GB=$(mm_gb_of "$SHRUNK_PV_BYTES")
READBACK_FAIL=""
[ "$SHRUNK_LV_GB" -ge 95 ] && [ "$SHRUNK_LV_GB" -le 105 ] || READBACK_FAIL="$READBACK_FAIL external1TB LV shrunk by ${SHRUNK_LV_GB} GB ($SHRUNK_LV_BYTES bytes), expected 95-105 GB;"
[ "$SHRUNK_PV_GB" -ge 95 ] && [ "$SHRUNK_PV_GB" -le 105 ] || READBACK_FAIL="$READBACK_FAIL external1TB PV shrunk by ${SHRUNK_PV_GB} GB ($SHRUNK_PV_BYTES bytes), expected 95-105 GB;"
[ "$EXT_UUID" = "$PRE_EXT_UUID" ] || READBACK_FAIL="$READBACK_FAIL external1TB volume UUID is ${EXT_UUID:-unknown}, expected unchanged $PRE_EXT_UUID;"
[ "$EXT_WHOLE" = "$PRE_EXT_WHOLE" ] || READBACK_FAIL="$READBACK_FAIL external1TB stack is on $EXT_WHOLE, expected unchanged external disk $PRE_EXT_WHOLE;"
[ "$UBUNTU_PV_SIZE_BYTES" = "$PRE_UBUNTU_PV_SIZE" ] || READBACK_FAIL="$READBACK_FAIL Ubuntu PV size is $UBUNTU_PV_SIZE_BYTES bytes, expected unchanged $PRE_UBUNTU_PV_SIZE bytes;"
[ "$UBUNTU_LV_SIZE_BYTES" = "$PRE_UBUNTU_LV_SIZE" ] || READBACK_FAIL="$READBACK_FAIL Ubuntu LV size is $UBUNTU_LV_SIZE_BYTES bytes, expected unchanged $PRE_UBUNTU_LV_SIZE bytes;"
[ "$BOOTER_COUNT" = "$PRE_BOOTER_COUNT" ] && [ "$BOOTER_SIG" = "$PRE_BOOTER_SIG" ] || READBACK_FAIL="$READBACK_FAIL booter partitions are count $BOOTER_COUNT sizes:$BOOTER_SIG, expected count $PRE_BOOTER_COUNT sizes:$PRE_BOOTER_SIG;"
[ "$BOOT_CEILING_BYTES" = "$PRE_BOOT_CEILING" ] || READBACK_FAIL="$READBACK_FAIL internal boot container ceiling is $BOOT_CEILING_BYTES bytes, expected unchanged $PRE_BOOT_CEILING bytes;"
[ "$MON_ROUTE" = "own-container" ] && [ "$MON_COUNT" = 1 ] || READBACK_FAIL="$READBACK_FAIL Monterey route is $MON_ROUTE (count $MON_COUNT), expected one volume in its own new external container;"
[ "$EXT_CONVERSION_STATUS" = "Complete" ] || READBACK_FAIL="$READBACK_FAIL external1TB conversion status is '${EXT_CONVERSION_STATUS:-unreadable}', expected Complete;"
if [ "$MON_ROUTE" = "own-container" ]; then
  mm_monterey_position_ok || READBACK_FAIL="$READBACK_FAIL post-state sequence is '$EXT_SEQUENCE', expected the Monterey APFS partition between the external1TB and Ubuntu physical volumes with both booters accounted;"
  MON_CEIL_GB=$(mm_gb_of "$MON_CEILING_BYTES")
  [ "$MON_CEIL_GB" -ge 90 ] && [ "$MON_CEIL_GB" -le 110 ] || READBACK_FAIL="$READBACK_FAIL Monterey container ceiling is ${MON_CEIL_GB} GB ($MON_CEILING_BYTES bytes), expected about 100 GB;"
  [ "$MON_FREE_BYTES" -ge $(( MIN_FREE_GB * 1000000000 )) ] || READBACK_FAIL="$READBACK_FAIL Monterey container free space is $(mm_gb_of "$MON_FREE_BYTES") GB ($MON_FREE_BYTES bytes), below the ${MIN_FREE_GB} GB floor (expected about 100 GB);"
fi
echo "Read-back identifiers (renumbering after partition insertion is accepted; identity above is by type, name, UUID, exact size, and sequence): external1TB LV $PRE_EXT_LV_ID -> $EXT_LV_ID, PV $PRE_EXT_PV_ID -> $EXT_PV_ID, Ubuntu LV $PRE_UBUNTU_LV_ID -> $UBUNTU_LV_ID, PV $PRE_UBUNTU_PV_ID -> $UBUNTU_PV_ID, Monterey container ${MON_CONTAINER:-none} volume ${MON_VOLUME_ID:-none}."
[ "$INTERNAL_SIG" = "$PRE_INTERNAL_SIG" ] || READBACK_FAIL="$READBACK_FAIL internal disk partition signature changed (was:$PRE_INTERNAL_SIG now:$INTERNAL_SIG);"
if [ -n "$READBACK_FAIL" ]; then
  mm_state "SPACE_PHASE_PARTIAL reason=readback-mismatch ext_lv_bytes=$EXT_LV_SIZE_BYTES shrunk_lv_bytes=$SHRUNK_LV_BYTES ext_pv_bytes=$EXT_PV_SIZE_BYTES shrunk_pv_bytes=$SHRUNK_PV_BYTES ubuntu_pv=$UBUNTU_PV_ID/$UBUNTU_PV_SIZE_BYTES monterey_route=$MON_ROUTE monterey_container=${MON_CONTAINER:-none} monterey_free_bytes=$MON_FREE_BYTES sequence=$EXT_SEQUENCE"
  mm_fail "Read-back mismatch after surgery:$READBACK_FAIL STOP — no retry, no second shrink, no further changes. Marker left at $MARKER. State file records the partial state honestly; boot Catalina from the internal disk as usual and report these lines exactly."
fi

rm -f "$MARKER"
mm_state "SPACE_PHASE_COMPLETED ext_lv=$EXT_LV_ID ext_lv_bytes=$EXT_LV_SIZE_BYTES shrunk_lv_bytes=$SHRUNK_LV_BYTES ext_pv=$EXT_PV_ID ext_pv_bytes=$EXT_PV_SIZE_BYTES shrunk_pv_bytes=$SHRUNK_PV_BYTES monterey_container=$MON_CONTAINER monterey_volume=$MON_VOLUME_ID monterey_free_bytes=$MON_FREE_BYTES boot_container=$BOOT_CONTAINER ubuntu_pv=$UBUNTU_PV_ID sequence=$EXT_SEQUENCE"
echo "Gate space-readback: PASS (external1TB LV shrunk ${SHRUNK_LV_GB} GB and PV shrunk ${SHRUNK_PV_GB} GB; Monterey container $MON_CONTAINER with $(mm_gb_of "$MON_FREE_BYTES") GB free between the external1TB and Ubuntu physical volumes; Ubuntu stack, both booters, and the internal disk unchanged; identifiers as reported above)"
echo "Phase S resolved: Monterey volume $MON_VOLUME_ID provisioned in its own external container $MON_CONTAINER."
echo "Next: phase A (fetch and verify), then phase B. Phase B will reuse this Monterey volume and will not add a second one."
