#!/bin/bash
# Phase-S-Space.command — space phase (0.2.0). Dry run first.
#
# Rig fact behind this phase: phase A on the rig STOPped correctly
# with 12 GB free against the 60 GB floor on the 100 GB Catalina
# container. Deviation from the 0.1.0 same-container design, stated
# plainly: the Catalina container sits immediately after
# external1TB in the external GPT (external1TB -> Catalina
# container -> Ubuntu), so space freed by shrinking external1TB
# precedes the Catalina container, and an APFS container grows only
# forward, toward Ubuntu. The Catalina container cannot grow into
# that freed space. This phase instead shrinks external1TB by a
# further 100 GB and creates a NEW APFS container holding the
# Monterey volume in the freed space, between external1TB and the
# Catalina container. Same +100 GB, same rollback: boot Catalina,
# delete the Monterey volume/container. The Catalina container,
# the Ubuntu/CoreStorage partition (also the Time Machine
# destination volume), external1TB data beyond this phase's marker
# file, and the internal High Sierra disk are not written by this
# phase. The only partition write is one
# diskutil resizeVolume on the runtime-discovered external1TB
# partition, after typed ARM, with the partition identity
# fingerprint re-verified immediately before the write and the
# partition table read back after it. Any mismatch is a STOP with
# exact figures; there is no retry loop and no second shrink.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
. "$RES/lib/common.sh"
mm_init S
mm_gates_basic

mm_layout_inventory
if [ "$LAYOUT_OK" != 1 ]; then
  echo "Layout order seen: ${ORDER_LINE:-unreadable}"
  mm_fail "External disk layout cannot be verified: $LAYOUT_ERROR. Phase S requires the recorded rig layout (external1TB HFS+, Catalina APFS container, and Ubuntu/CoreStorage on one external disk) and refuses to guess. Nothing was changed."
fi
mm_layout_print

# --- Identity gates ---
[ "$EXT_LOCATION" = "External" ] || mm_fail "external1TB reports Device Location '${EXT_LOCATION:-unknown}', not External. Refusing. Nothing was changed."
case "$EXT_FS" in
  *HFS+*) : ;;
  *) mm_fail "external1TB filesystem is '${EXT_FS:-unknown}', not Journaled HFS+. This phase never erases or converts a partition. Nothing was changed." ;;
esac
# Boot-container identity: the layout's Catalina container must be
# the container this Catalina system booted from (CONTAINER from
# diskutil info /). BOOT_WHOLE is that container's synthesized disk,
# not a physical disk, so no physical-vs-synthesized comparison is
# made or claimed; the physical-disk gates are Device Location
# External above, inequality with the internal disk below, and the
# boot container's physical store sitting on EXT_WHOLE (inventory).
[ "$CAT_CONTAINER" = "$CONTAINER" ] || mm_fail "Boot container mismatch: this Catalina system booted from container $CONTAINER, but the external layout names $CAT_CONTAINER as the container holding $CATALINA_VOLUME_NAME. Refusing surgery from a layout that does not describe the boot container. Nothing was changed."
echo "Gate boot-container: PASS (layout Catalina container $CAT_CONTAINER is the boot container, physical store $CAT_PHYS_ID on $EXT_WHOLE)"
[ -n "$INTERNAL_WHOLE" ] || mm_fail "Cannot identify the internal disk in diskutil list. Refusing to proceed without knowing which disk must stay untouched. Nothing was changed."
[ "$EXT_WHOLE" != "$INTERNAL_WHOLE" ] || mm_fail "external1TB is on the internal disk $INTERNAL_WHOLE. Refusing. Nothing was changed."
echo "Gate external-disk: PASS ($EXT_WHOLE reports Device Location External, is not the internal disk $INTERNAL_WHOLE, and holds the boot Catalina container's physical store)"
[ "$UBUNTU_COUNT" = 1 ] || mm_fail "Found $UBUNTU_COUNT Ubuntu/CoreStorage partitions on $EXT_WHOLE, expected exactly 1. Nothing was changed."
echo "Gate ubuntu-present: PASS ($UBUNTU_ID, $(mm_gb_of "$UBUNTU_SIZE_BYTES") GB, on $EXT_WHOLE; never touched)"
echo "Gate catalina-container: PASS ($CAT_CONTAINER, physical store $CAT_PHYS_ID on $EXT_WHOLE, $(mm_gb_of "$CAT_FREE_BYTES") GB free)"

MARKER="$EXTERNAL_MOUNT/.AcademyMontereySpace"

# --- Already provisioned / ambiguous Monterey states ---
if [ "$MON_COUNT" -gt 1 ]; then
  mm_fail "Found $MON_COUNT volumes named '$TARGET_VOLUME'. Ambiguous — refusing to shrink anything. Nothing was changed."
fi
if [ "$MON_ROUTE" = "catalina-container" ]; then
  mm_fail "A Monterey volume ($MON_VOLUME_ID) already exists in the Catalina container $CAT_CONTAINER. Phase S will not add a second container beside it; phase A/B use that volume when the container meets the 60 GB floor. Nothing was changed."
fi
if [ "$MON_ROUTE" = "ambiguous" ]; then
  mm_fail "A Monterey volume exists but its container cannot be classified (container ${MON_CONTAINER:-unknown}, physical store ${MON_PHYS_ID:-unknown}). Ambiguous — refusing. Nothing was changed."
fi
if [ "$MON_ROUTE" = "own-container" ]; then
  mm_monterey_order_ok || mm_fail "Monterey container $MON_CONTAINER exists but is not in the recorded adjacent position external1TB -> Monterey container -> Catalina container -> Ubuntu. Order seen: $ORDER_LINE (indices external1TB $EXT_INDEX, Monterey container ${MON_PHYS_INDEX:-unknown}, Catalina container $CAT_PHYS_INDEX, Ubuntu $UBUNTU_INDEX). Refusing to call this provisioned or to shrink anything. Nothing was changed."
  if [ "$MON_FREE_BYTES" -ge $(( MIN_FREE_GB * 1000000000 )) ]; then
    echo "Already provisioned: Monterey volume $MON_VOLUME_ID in its own container $MON_CONTAINER with $(mm_gb_of "$MON_FREE_BYTES") GB free ($MON_FREE_BYTES bytes), at or above the ${MIN_FREE_GB} GB floor, in the recorded adjacent position. Space phase is complete; no shrink will run again. Next: phase A, then phase B."
    # Reconciliation: a previous run may have completed the surgery
    # but stopped at read-back (for example on an identifier
    # renumber), leaving the marker and a partial state. The layout
    # verified above is the substance; clean the marker and record
    # completion instead of leaving state permanently partial.
    if [ -f "$MARKER" ] || { mm_space_state_partial && ! mm_space_state_completed; }; then
      rm -f "$MARKER"
      echo "Reconciled: stale space-phase marker removed and completion recorded from the verified provisioned layout; no shrink ran."
      mm_state "SPACE_PHASE_COMPLETED reconciled=already-provisioned-rerun ext_id=$EXT_ID ext_bytes=$EXT_SIZE_BYTES monterey_container=$MON_CONTAINER monterey_volume=$MON_VOLUME_ID monterey_free_bytes=$MON_FREE_BYTES catalina_container=$CAT_CONTAINER ubuntu=$UBUNTU_ID"
    fi
    mm_state "SPACE_PHASE_ALREADY_PROVISIONED container=$MON_CONTAINER volume=$MON_VOLUME_ID free_bytes=$MON_FREE_BYTES"
    exit 0
  fi
  mm_fail "Monterey container $MON_CONTAINER exists but shows only $(mm_gb_of "$MON_FREE_BYTES") GB free ($MON_FREE_BYTES bytes), below the ${MIN_FREE_GB} GB floor. Phase S will not shrink external1TB a second time; freeing space is an owner ruling. Nothing was changed."
fi

# --- No-second-shrink guards ---
if mm_space_state_completed; then
  mm_fail "State file records SPACE_PHASE_COMPLETED but no Monterey container is visible now. Refusing a second shrink; the layout needs owner inspection (diskutil list $EXT_WHOLE; diskutil apfs list). Nothing was changed."
fi
if [ -f "$MARKER" ]; then
  mm_fail "Space-phase marker $MARKER exists but no Monterey container is present — a previous run stopped mid-surgery. Refusing a second shrink; inspect with: diskutil list $EXT_WHOLE and diskutil apfs list. Nothing was changed."
fi

# --- Recorded size class and fingerprint completeness ---
# external1TB was 949.9 GB before the Catalina shrink and about
# 849.9 GB after it. A partition already near 749.9 GB has likely
# been shrunk by this phase before; refuse a second shrink even if
# the state file and marker are gone.
EXT_SIZE_GB=$(mm_gb_of "$EXT_SIZE_BYTES")
if [ "$EXT_SIZE_GB" -lt 800 ] || [ "$EXT_SIZE_GB" -gt 900 ]; then
  mm_fail "external1TB is ${EXT_SIZE_GB} GB ($EXT_SIZE_BYTES bytes), outside the recorded 800-900 GB class (about 849.9 GB after the Catalina shrink). It may already have been shrunk by this phase, or this is not the recorded rig layout. Refusing. Nothing was changed."
fi
[ -n "$EXT_UUID" ] || mm_fail "external1TB volume UUID is unreadable; the identity fingerprint would be incomplete. Refusing. Nothing was changed."
[ "$UBUNTU_SIZE_BYTES" -gt 0 ] || mm_fail "Ubuntu partition size is unreadable; its unchanged size could not be verified after surgery. Refusing. Nothing was changed."
echo "Gate size-class: PASS (external1TB ${EXT_SIZE_GB} GB in the recorded class; UUID and Ubuntu size readable)"

# --- Exact order and adjacency ---
if [ "$CAT_PHYS_INDEX" != $(( EXT_INDEX + 1 )) ] || [ "$UBUNTU_INDEX" != $(( CAT_PHYS_INDEX + 1 )) ]; then
  mm_fail "Partition order is not exactly external1TB -> Catalina container -> Ubuntu in adjacent partitions. Order seen: $ORDER_LINE (indices external1TB $EXT_INDEX, Catalina container $CAT_PHYS_INDEX, Ubuntu $UBUNTU_INDEX). Ambiguous layout — STOP. Nothing was changed."
fi
echo "Gate layout-order: PASS (external1TB $EXT_ID index $EXT_INDEX, Catalina container $CAT_PHYS_ID index $CAT_PHYS_INDEX, Ubuntu $UBUNTU_ID index $UBUNTU_INDEX, adjacent in that order)"

# --- Space phase unnecessary ---
if [ "$CAT_FREE_BYTES" -ge $(( MIN_FREE_GB * 1000000000 )) ]; then
  echo "Space phase unnecessary: the Catalina container $CAT_CONTAINER already shows $(mm_gb_of "$CAT_FREE_BYTES") GB free ($CAT_FREE_BYTES bytes), at or above the ${MIN_FREE_GB} GB floor. No shrink will run. Next: phase A, then phase B (legacy same-container route)."
  mm_state "SPACE_PHASE_UNNECESSARY catalina_container=$CAT_CONTAINER free_bytes=$CAT_FREE_BYTES"
  exit 0
fi

# --- external1TB free-space gate ---
if [ "$EXT_FREE_BYTES" -lt "$SPACE_EXT_MIN_FREE_BYTES" ]; then
  mm_fail "external1TB free space is $(mm_gb_of "$EXT_FREE_BYTES") GB ($EXT_FREE_BYTES bytes), below the ${SPACE_EXT_MIN_FREE_GB} GB required before shrinking it by ${SPACE_SHRINK_GB} GB. The floor is the ${SPACE_SHRINK_GB} GB shrink plus a 50 GB margin so external1TB keeps at least 50 GB free afterward; a near-full HFS+ volume resizes badly. Free space on external1TB or stop; this package never deletes user data to make room. Nothing was changed."
fi
echo "Gate external-free: PASS ($(mm_gb_of "$EXT_FREE_BYTES") GB free on external1TB; shrink ${SPACE_SHRINK_GB} GB leaves at least 50 GB free there)"

mm_gate_backup

# --- Dry-run plan: exact command, byte sizes, expected post-state ---
NEW_EXT_SIZE_BYTES=$(( EXT_SIZE_BYTES - SPACE_SHRINK_BYTES ))
FINGERPRINT="$EXT_ID|$EXT_UUID|$EXT_SIZE_BYTES|$EXT_FS|$EXT_WHOLE"
echo "Deviation, plainly: the Catalina container cannot grow into space freed before it, so this creates a second APFS container for Monterey instead of growing the Catalina container. Same +100 GB; the Catalina container itself is untouched."
echo "Planned command (only after ARM, fingerprint re-verified immediately before):"
echo "  diskutil resizeVolume $EXT_ID ${NEW_EXT_SIZE_BYTES}B APFS $TARGET_VOLUME 0b"
echo "external1TB: $EXT_SIZE_BYTES bytes -> $NEW_EXT_SIZE_BYTES bytes (shrink $SPACE_SHRINK_BYTES bytes). APFS name $TARGET_VOLUME is the volume created in the new container."
echo "Expected post-state order: external1TB $EXT_ID -> Monterey container (new, about 100 GB, Monterey volume) -> Catalina container $CAT_PHYS_ID/$CAT_CONTAINER (size $CAT_CONTAINER_SIZE_BYTES bytes, unchanged) -> Ubuntu $UBUNTU_ID ($UBUNTU_SIZE_BYTES bytes, unchanged). Internal disk $INTERNAL_WHOLE is not in the command path."
echo "Rollback: boot Catalina and delete the Monterey volume/container in Disk Utility; never delete Ubuntu, external1TB, or the Catalina container."

if ! mm_arm "run exactly: diskutil resizeVolume $EXT_ID ${NEW_EXT_SIZE_BYTES}B APFS $TARGET_VOLUME 0b — shrink external1TB by 100 GB and create a new APFS container holding the Monterey volume in the freed space. Catalina container, Ubuntu, and the internal disk are not written; external1TB data is untouched beyond the marker file."; then
  exit 0
fi

# --- Fingerprint re-verification immediately before the write ---
PRE_EXT_SIZE=$EXT_SIZE_BYTES; PRE_UBUNTU_ID=$UBUNTU_ID
PRE_UBUNTU_SIZE=$UBUNTU_SIZE_BYTES; PRE_CAT_CONTAINER=$CAT_CONTAINER
PRE_CAT_SIZE=$CAT_CONTAINER_SIZE_BYTES; PRE_INTERNAL_SIG=$INTERNAL_SIG
PRE_EXT_UUID=$EXT_UUID; PRE_EXT_WHOLE=$EXT_WHOLE; PRE_EXT_INDEX=$EXT_INDEX
PRE_UBUNTU_INDEX=$UBUNTU_INDEX; PRE_CAT_PHYS_INDEX=$CAT_PHYS_INDEX
mm_layout_inventory
[ "$LAYOUT_OK" = 1 ] || mm_fail "Layout re-read before the write failed: $LAYOUT_ERROR. Refusing to shrink on a drifted layout. Nothing was changed."
NOW_FINGERPRINT="$EXT_ID|$EXT_UUID|$EXT_SIZE_BYTES|$EXT_FS|$EXT_WHOLE"
[ "$NOW_FINGERPRINT" = "$FINGERPRINT" ] || mm_fail "external1TB identity fingerprint drifted between the dry run and the write (was $FINGERPRINT, now $NOW_FINGERPRINT). Refusing to shrink a swapped or changed partition. Nothing was changed."
[ "$MON_COUNT" = 0 ] || mm_fail "A Monterey volume appeared between the dry run and the write (count $MON_COUNT). Refusing a second provision. Nothing was changed."
[ "$UBUNTU_ID" = "$PRE_UBUNTU_ID" ] && [ "$UBUNTU_SIZE_BYTES" = "$PRE_UBUNTU_SIZE" ] || mm_fail "Ubuntu partition drifted before the write (was $PRE_UBUNTU_ID $PRE_UBUNTU_SIZE bytes, now $UBUNTU_ID $UBUNTU_SIZE_BYTES bytes). Nothing was changed."
[ "$CAT_CONTAINER" = "$PRE_CAT_CONTAINER" ] && [ "$CAT_CONTAINER_SIZE_BYTES" = "$PRE_CAT_SIZE" ] || mm_fail "Catalina container drifted before the write (was $PRE_CAT_CONTAINER $PRE_CAT_SIZE bytes, now $CAT_CONTAINER $CAT_CONTAINER_SIZE_BYTES bytes). Nothing was changed."
if mm_space_state_completed || [ -f "$MARKER" ]; then
  mm_fail "Space phase already recorded or marked before the write. Refusing a second shrink. Nothing was changed."
fi
# Re-check the gates ARM deliberation could have invalidated: free
# space, adjacency, location, internal-disk inequality, and boot
# container identity, all on the fresh inventory.
[ "$EXT_LOCATION" = "External" ] || mm_fail "external1TB Device Location drifted to '${EXT_LOCATION:-unknown}' before the write. Nothing was changed."
[ "$EXT_FREE_BYTES" -ge "$SPACE_EXT_MIN_FREE_BYTES" ] || mm_fail "external1TB free space fell to $(mm_gb_of "$EXT_FREE_BYTES") GB ($EXT_FREE_BYTES bytes) before the write, below the ${SPACE_EXT_MIN_FREE_GB} GB required. Refusing to shrink. Nothing was changed."
[ "$CAT_PHYS_INDEX" = $(( EXT_INDEX + 1 )) ] && [ "$UBUNTU_INDEX" = $(( CAT_PHYS_INDEX + 1 )) ] || mm_fail "Partition adjacency drifted before the write (indices external1TB $EXT_INDEX, Catalina container $CAT_PHYS_INDEX, Ubuntu $UBUNTU_INDEX). Nothing was changed."
[ "$EXT_WHOLE" != "$INTERNAL_WHOLE" ] && [ -n "$INTERNAL_WHOLE" ] || mm_fail "Internal-disk identity drifted before the write. Nothing was changed."
[ "$CAT_CONTAINER" = "$CONTAINER" ] || mm_fail "Boot container identity drifted before the write (boot $CONTAINER, layout $CAT_CONTAINER). Nothing was changed."
echo "Gate fingerprint: PASS ($FINGERPRINT unchanged immediately before write; free space, adjacency, location, and boot container re-verified)"

echo "started $(date) version=$MM_VERSION ext_id=$EXT_ID ext_whole=$EXT_WHOLE orig_bytes=$PRE_EXT_SIZE" > "$MARKER" || mm_fail "Cannot write space-phase marker on $EXTERNAL_MOUNT. Refusing surgery without a resume guard. Nothing was changed."
mm_state "SPACE_PHASE_STARTED ext_id=$EXT_ID ext_whole=$EXT_WHOLE orig_bytes=$PRE_EXT_SIZE new_bytes=$NEW_EXT_SIZE_BYTES"

# --- The single surgery command. No sudo, per the Catalina
# resizeVolume precedent; no other resize, erase, or delete. ---
echo "PARTITION SURGERY: shrinking $EXT_ID by ${SPACE_SHRINK_GB} GB and creating the Monterey APFS container in the freed space ..."
if ! diskutil resizeVolume "$EXT_ID" "${NEW_EXT_SIZE_BYTES}B" APFS "$TARGET_VOLUME" 0b; then
  mm_state "SPACE_PHASE_PARTIAL reason=resizeVolume-failed ext_id=$EXT_ID orig_bytes=$PRE_EXT_SIZE marker=$MARKER"
  mm_fail "diskutil resizeVolume failed on $EXT_ID. STOP — no retry, no second shrink, no further changes. Marker left at $MARKER; inspect with: diskutil list $EXT_WHOLE and diskutil apfs list. Boot Catalina as usual; Ubuntu and the Catalina container were not in the command path."
fi
echo "resizeVolume reported success. Reading the partition table back ..."

# --- Post-surgery read-back gates ---
mm_layout_inventory
if [ "$LAYOUT_OK" != 1 ]; then
  mm_state "SPACE_PHASE_PARTIAL reason=readback-layout-unreadable error=$LAYOUT_ERROR"
  mm_fail "Read-back after surgery cannot verify the layout: $LAYOUT_ERROR. Order seen: ${ORDER_LINE:-unreadable}. STOP — no retry, no second shrink. Marker left at $MARKER. Report these lines exactly."
fi
mm_layout_print
SHRUNK_BYTES=$(( PRE_EXT_SIZE - EXT_SIZE_BYTES ))
SHRUNK_GB=$(mm_gb_of "$SHRUNK_BYTES")
# Identity by substance, not BSD name: inserting a partition may
# renumber GPT slice identifiers and synthesized container disks
# (for example Ubuntu disk2s4 to disk2s7, Catalina container disk3
# to disk5). Identifiers are reported, never required unchanged.
# What must hold exactly: external1TB volume UUID, whole disk, and
# index; exactly one Apple_CoreStorage Ubuntu partition of the
# exact pre-surgery size; exactly one Catalina-External volume in
# a container of the exact pre-surgery ceiling; exact adjacent
# order external1TB -> Monterey container -> Catalina container ->
# Ubuntu; Monterey container ceiling and free space; internal disk
# signature.
READBACK_FAIL=""
[ "$SHRUNK_GB" -ge 95 ] && [ "$SHRUNK_GB" -le 105 ] || READBACK_FAIL="$READBACK_FAIL external1TB shrunk by ${SHRUNK_GB} GB ($SHRUNK_BYTES bytes), expected 95-105 GB;"
[ "$EXT_UUID" = "$PRE_EXT_UUID" ] || READBACK_FAIL="$READBACK_FAIL external1TB volume UUID is ${EXT_UUID:-unknown}, expected unchanged $PRE_EXT_UUID;"
[ "$EXT_WHOLE" = "$PRE_EXT_WHOLE" ] && [ "$EXT_INDEX" = "$PRE_EXT_INDEX" ] || READBACK_FAIL="$READBACK_FAIL external1TB is $EXT_ID on $EXT_WHOLE at index $EXT_INDEX, expected whole disk $PRE_EXT_WHOLE at index $PRE_EXT_INDEX;"
[ "$UBUNTU_COUNT" = 1 ] || READBACK_FAIL="$READBACK_FAIL found $UBUNTU_COUNT Apple_CoreStorage partitions named Ubuntu, expected exactly 1;"
[ "$UBUNTU_SIZE_BYTES" = "$PRE_UBUNTU_SIZE" ] || READBACK_FAIL="$READBACK_FAIL Ubuntu size is $UBUNTU_SIZE_BYTES bytes, expected unchanged $PRE_UBUNTU_SIZE bytes;"
[ "$CAT_COUNT" = 1 ] || READBACK_FAIL="$READBACK_FAIL found $CAT_COUNT APFS volumes named $CATALINA_VOLUME_NAME, expected exactly 1;"
[ "$CAT_CONTAINER_SIZE_BYTES" = "$PRE_CAT_SIZE" ] || READBACK_FAIL="$READBACK_FAIL Catalina container size is $CAT_CONTAINER_SIZE_BYTES bytes, expected unchanged $PRE_CAT_SIZE bytes;"
[ "$MON_ROUTE" = "own-container" ] || READBACK_FAIL="$READBACK_FAIL Monterey route is $MON_ROUTE (count $MON_COUNT), expected one volume in its own new container;"
if [ "$MON_ROUTE" = "own-container" ]; then
  [ "$MON_CONTAINER" != "$CAT_CONTAINER" ] || READBACK_FAIL="$READBACK_FAIL Monterey container $MON_CONTAINER is the Catalina container, expected a distinct new container;"
  mm_monterey_order_ok || READBACK_FAIL="$READBACK_FAIL post-state order is not external1TB -> Monterey container -> Catalina container -> Ubuntu adjacent (indices $EXT_INDEX, $MON_PHYS_INDEX, $CAT_PHYS_INDEX, $UBUNTU_INDEX);"
  MON_CEIL_GB=$(mm_gb_of "$MON_CONTAINER_SIZE_BYTES")
  [ "$MON_CEIL_GB" -ge 90 ] && [ "$MON_CEIL_GB" -le 110 ] || READBACK_FAIL="$READBACK_FAIL Monterey container ceiling is ${MON_CEIL_GB} GB ($MON_CONTAINER_SIZE_BYTES bytes), expected about 100 GB;"
  [ "$MON_FREE_BYTES" -ge $(( MIN_FREE_GB * 1000000000 )) ] || READBACK_FAIL="$READBACK_FAIL Monterey container free space is $(mm_gb_of "$MON_FREE_BYTES") GB ($MON_FREE_BYTES bytes), below the ${MIN_FREE_GB} GB floor (expected about 100 GB);"
fi
echo "Read-back identifiers (renumbering after partition insertion is accepted; identity above is by type, name, exact size, and adjacent index): Ubuntu $PRE_UBUNTU_ID -> $UBUNTU_ID, Catalina container $PRE_CAT_CONTAINER -> $CAT_CONTAINER, external1TB $EXT_ID."
[ "$INTERNAL_SIG" = "$PRE_INTERNAL_SIG" ] || READBACK_FAIL="$READBACK_FAIL internal disk partition signature changed (was:$PRE_INTERNAL_SIG now:$INTERNAL_SIG);"
if [ -n "$READBACK_FAIL" ]; then
  mm_state "SPACE_PHASE_PARTIAL reason=readback-mismatch ext_bytes=$EXT_SIZE_BYTES shrunk_bytes=$SHRUNK_BYTES ubuntu=$UBUNTU_ID/$UBUNTU_SIZE_BYTES catalina_container=$CAT_CONTAINER/$CAT_CONTAINER_SIZE_BYTES monterey_route=$MON_ROUTE monterey_container=${MON_CONTAINER:-none} monterey_free_bytes=$MON_FREE_BYTES"
  mm_fail "Read-back mismatch after surgery:$READBACK_FAIL STOP — no retry, no second shrink, no further changes. Marker left at $MARKER. State file records the partial state honestly; boot Catalina as usual and report these lines exactly."
fi

rm -f "$MARKER"
mm_state "SPACE_PHASE_COMPLETED ext_id=$EXT_ID ext_bytes=$EXT_SIZE_BYTES shrunk_bytes=$SHRUNK_BYTES monterey_container=$MON_CONTAINER monterey_volume=$MON_VOLUME_ID monterey_free_bytes=$MON_FREE_BYTES catalina_container=$CAT_CONTAINER ubuntu=$UBUNTU_ID"
echo "Gate space-readback: PASS (external1TB shrunk ${SHRUNK_GB} GB; Monterey container $MON_CONTAINER with $(mm_gb_of "$MON_FREE_BYTES") GB free; Catalina container and Ubuntu unchanged in size, name, and adjacent order, identifiers as reported above; internal disk untouched)"
echo "Phase S resolved: Monterey volume $MON_VOLUME_ID provisioned in its own container $MON_CONTAINER."
echo "Next: phase A (fetch and verify), then phase B. Phase B will reuse this Monterey volume and will not add a second one."
