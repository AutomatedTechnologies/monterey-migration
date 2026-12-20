# space.sh — 0.2.0 space-phase layout inventory and target-space gate.
# Sourced by lib/common.sh. Bash 3.2 / BSD clean.
#
# Why a second container (deviation from the 0.1.0 same-container
# design, stated plainly): on the rig the external GPT order is
# EFI | external1TB (HFS+) | Catalina APFS container | Ubuntu
# (CoreStorage) | Apple_Boot. The Catalina container was inserted
# immediately after external1TB by the Catalina surgery. Shrinking
# external1TB again frees space BEFORE the Catalina container, and
# an APFS container grows only forward, into space after it — where
# Ubuntu sits. The Catalina container therefore cannot grow into
# the freed space. Phase S instead shrinks external1TB by a further
# 100 GB and creates a NEW APFS container holding the Monterey
# volume in the freed space, between external1TB and the Catalina
# container. Same +100 GB, same rollback (boot Catalina; delete the
# Monterey volume/container). The Catalina container partition,
# Ubuntu, and the internal disk are not written by phase S.
#
# Staging (verifier D1 fix): on the space route the Catalina
# container still has only its recorded 12 GB free, so phases A/B
# must not stage there. Downloads, the expanded Monterey installer
# app, and OpenCore-Patcher.app all stage on external1TB (work dir
# MontereyMigrationWork, apps under its Applications folder,
# installer -target the external1TB mount), gated on external1TB
# free space before ARM. The Monterey volume itself is never a
# staging area: it must reach phase C empty or near-empty. On the
# legacy route (Monterey volume in, or to be added to, the Catalina
# container at or above the 60 GB floor) staging stays in the home
# work dir and /Applications, gated on Catalina container free
# space against the same budget.
#
# Inventory seam: diskutil list + diskutil apfs list + diskutil info
# on the external1TB mount, the Ubuntu partition, and any Monterey
# volume. Off-machine tests stub diskutil on PATH with recorded
# layouts; on the rig these are live reads. Identifiers are always
# runtime-discovered, never hardcoded.

SPACE_SHRINK_GB=100
SPACE_SHRINK_BYTES=100000000000
# external1TB free-space floor before the shrink: the 100 GB shrink
# plus a 50 GB margin, so external1TB keeps at least 50 GB free
# after the shrink. A near-full HFS+ volume resizes badly and the
# data volume must stay healthy; the margin is the guard.
SPACE_EXT_MIN_FREE_GB=150
SPACE_EXT_MIN_FREE_BYTES=150000000000
EXTERNAL_VOLUME_NAME="external1TB"
EXTERNAL_MOUNT="${MONTEREY_EXTERNAL_MOUNT:-/Volumes/external1TB}"
CATALINA_VOLUME_NAME="Catalina-External"

mm_gb_of() { # bytes -> whole GB (decimal, as diskutil reports)
  case "${1:-}" in ''|*[!0-9]*) echo 0 ;; *) echo $(( $1 / 1000000000 )) ;; esac
}

mm_bytes_in() { # $1 text like "849.9 GB (849900000000 Bytes) ..."
  printf '%s' "$1" | awk -F'[()]' '{print $2}' | awk '{print $1}'
}

# Parse diskutil list into records: whole|kind|index|type|name|id
mm_list_records() {
  printf '%s\n' "$1" | awk '
    /^\/dev\/disk[0-9]+ \(/ {
      whole = $1; sub(/^\/dev\//, "", whole)
      kind = $2; gsub(/[(),]/, "", kind); next }
    /^[[:space:]]*[0-9]+:/ {
      idx = $1; sub(/:$/, "", idx); id = $NF; type = $2; name = ""
      for (i = 3; i <= NF - 3; i++) name = name (i > 3 ? " " : "") $i
      print whole "|" kind "|" idx "|" type "|" name "|" id }'
}

# Parse diskutil apfs list into records:
#   CEILING|container|bytes  NOTALLOC|container|bytes
#   PHYS|container|partition  VOLUME|container|volume-id|name
mm_apfs_records() {
  printf '%s\n' "$1" | awk '
    function bytes_of(line,   m) {
      if (match(line, /[0-9]+ B/)) return substr(line, RSTART, RLENGTH - 2)
      return "" }
    $2 == "Container" && $3 ~ /^disk[0-9]+$/ { container = $3; vol = ""; next }
    /APFS Container Reference:/ { container = $NF; next }
    /Size \(Capacity Ceiling\):/ { print "CEILING|" container "|" bytes_of($0); next }
    /Capacity Not Allocated:/ { print "NOTALLOC|" container "|" bytes_of($0); next }
    $2 == "Physical" && $3 == "Store" { print "PHYS|" container "|" $4; next }
    $2 == "Volume" && $3 ~ /^disk[0-9]+s[0-9]+$/ { vol = $3; next }
    /^[[:space:]]*Name:/ && vol != "" {
      name = $0; sub(/^[^:]*:[[:space:]]*/, "", name)
      sub(/ \(Case-insensitive\)$/, "", name)
      sub(/ \(Case-sensitive\)$/, "", name)
      print "VOLUME|" container "|" vol "|" name; vol = ""; next }'
}

# Full layout inventory. Sets LAYOUT_* / EXT_* / UBUNTU_* / CAT_* /
# MON_* globals. Never exits: LAYOUT_OK=1 only when every core fact
# was read; otherwise LAYOUT_ERROR names the gap and the caller
# decides (phase S STOPs; phases A/B fall back only when the layout
# is not recognized at all, and STOP when it is recognized but
# incomplete or ambiguous).
mm_layout_inventory() {
  LAYOUT_OK=0; LAYOUT_RECOGNIZED=0; LAYOUT_ERROR=""
  EXT_ID=""; EXT_WHOLE=""; EXT_INDEX=""; EXT_SIZE_BYTES=0; EXT_COUNT=0
  EXT_FREE_BYTES=0; EXT_UUID=""; EXT_FS=""; EXT_LOCATION=""
  UBUNTU_ID=""; UBUNTU_INDEX=""; UBUNTU_SIZE_BYTES=0; UBUNTU_COUNT=0
  CAT_CONTAINER=""; CAT_PHYS_ID=""; CAT_PHYS_INDEX=""; CAT_COUNT=0
  CAT_CONTAINER_SIZE_BYTES=0; CAT_FREE_BYTES=0; CAT_VOLUME_ID=""
  MON_COUNT=0; MON_VOLUME_ID=""; MON_CONTAINER=""; MON_PHYS_ID=""
  MON_PHYS_INDEX=""; MON_CONTAINER_SIZE_BYTES=0; MON_FREE_BYTES=0
  MON_ROUTE="none"; INTERNAL_WHOLE=""; INTERNAL_SIG=""
  ORDER_LINE=""; EXT_PARTITIONS_LINE=""

  _list=$(diskutil list 2>/dev/null) || _list=""
  _apfs=$(diskutil apfs list 2>/dev/null) || _apfs=""
  if [ -z "$_list" ]; then LAYOUT_ERROR="diskutil list returned nothing"; return; fi

  # Partition records into indexed arrays (bash 3.2: no assoc arrays).
  _np=0
  while IFS='|' read -r _whole _kind _idx _type _name _id; do
    [ -n "$_whole" ] || continue
    P_WHOLE[$_np]="$_whole"; P_KIND[$_np]="$_kind"; P_IDX[$_np]="$_idx"
    P_TYPE[$_np]="$_type"; P_NAME[$_np]="$_name"; P_ID[$_np]="$_id"
    _np=$(( _np + 1 ))
  done <<MMEOF
$(mm_list_records "$_list")
MMEOF

  # APFS container records.
  _nc=0; _nv=0
  while IFS='|' read -r _tag _cont _a _b; do
    case "$_tag" in
      CEILING|NOTALLOC|PHYS)
        _slot=-1; _i=0
        while [ "$_i" -lt "$_nc" ]; do
          [ "${C_ID[$_i]}" = "$_cont" ] && _slot=$_i
          _i=$(( _i + 1 ))
        done
        if [ "$_slot" -lt 0 ]; then
          _slot=$_nc; C_ID[$_slot]="$_cont"; C_CEIL[$_slot]=0
          C_FREE[$_slot]=0; C_PHYS[$_slot]=""; _nc=$(( _nc + 1 ))
        fi
        case "$_tag" in
          CEILING) C_CEIL[$_slot]="$_a" ;;
          NOTALLOC) C_FREE[$_slot]="$_a" ;;
          PHYS) C_PHYS[$_slot]="$_a" ;;
        esac ;;
      VOLUME)
        V_CONT[$_nv]="$_cont"; V_ID[$_nv]="$_a"; V_NAME[$_nv]="$_b"
        _nv=$(( _nv + 1 )) ;;
    esac
  done <<MMEOF
$(mm_apfs_records "$_apfs")
MMEOF

  # Locate external1TB, internal disk, and the named APFS volumes.
  _i=0
  while [ "$_i" -lt "$_np" ]; do
    if [ "${P_KIND[$_i]}" = "internal" ] && [ -z "$INTERNAL_WHOLE" ]; then
      INTERNAL_WHOLE="${P_WHOLE[$_i]}"
    fi
    if [ "${P_KIND[$_i]}" = "internal" ]; then
      INTERNAL_SIG="$INTERNAL_SIG ${P_IDX[$_i]}:${P_TYPE[$_i]}:${P_NAME[$_i]}:${P_ID[$_i]}"
    fi
    if [ "${P_TYPE[$_i]}" = "Apple_HFS" ] && [ "${P_NAME[$_i]}" = "$EXTERNAL_VOLUME_NAME" ]; then
      EXT_COUNT=$(( EXT_COUNT + 1 ))
      EXT_ID="${P_ID[$_i]}"; EXT_WHOLE="${P_WHOLE[$_i]}"; EXT_INDEX="${P_IDX[$_i]}"
      LAYOUT_RECOGNIZED=1
    fi
    _i=$(( _i + 1 ))
  done
  if [ "$LAYOUT_RECOGNIZED" = 0 ]; then
    LAYOUT_ERROR="no Apple_HFS partition named $EXTERNAL_VOLUME_NAME in diskutil list"
    return
  fi
  if [ "$EXT_COUNT" != 1 ]; then
    LAYOUT_ERROR="found $EXT_COUNT Apple_HFS partitions named $EXTERNAL_VOLUME_NAME, expected exactly 1"
    return
  fi

  _i=0
  while [ "$_i" -lt "$_nv" ]; do
    if [ "${V_NAME[$_i]}" = "$CATALINA_VOLUME_NAME" ]; then
      CAT_COUNT=$(( CAT_COUNT + 1 ))
      CAT_CONTAINER="${V_CONT[$_i]}"; CAT_VOLUME_ID="${V_ID[$_i]}"
    fi
    if [ "${V_NAME[$_i]}" = "$TARGET_VOLUME" ]; then
      MON_COUNT=$(( MON_COUNT + 1 ))
      MON_CONTAINER="${V_CONT[$_i]}"; MON_VOLUME_ID="${V_ID[$_i]}"
    fi
    _i=$(( _i + 1 ))
  done

  # Container facts for the Catalina and Monterey containers.
  _i=0
  while [ "$_i" -lt "$_nc" ]; do
    if [ "${C_ID[$_i]}" = "$CAT_CONTAINER" ] && [ -n "$CAT_CONTAINER" ]; then
      CAT_CONTAINER_SIZE_BYTES="${C_CEIL[$_i]}"; CAT_FREE_BYTES="${C_FREE[$_i]}"
      CAT_PHYS_ID="${C_PHYS[$_i]}"
    fi
    if [ "${C_ID[$_i]}" = "$MON_CONTAINER" ] && [ -n "$MON_CONTAINER" ]; then
      MON_CONTAINER_SIZE_BYTES="${C_CEIL[$_i]}"; MON_FREE_BYTES="${C_FREE[$_i]}"
      MON_PHYS_ID="${C_PHYS[$_i]}"
    fi
    _i=$(( _i + 1 ))
  done
  case "$CAT_CONTAINER_SIZE_BYTES" in ''|*[!0-9]*) CAT_CONTAINER_SIZE_BYTES=0 ;; esac
  case "$CAT_FREE_BYTES" in ''|*[!0-9]*) CAT_FREE_BYTES=0 ;; esac
  case "$MON_CONTAINER_SIZE_BYTES" in ''|*[!0-9]*) MON_CONTAINER_SIZE_BYTES=0 ;; esac
  case "$MON_FREE_BYTES" in ''|*[!0-9]*) MON_FREE_BYTES=0 ;; esac

  # Partitions on the external whole disk: Ubuntu, container
  # physical stores, order line.
  _i=0
  while [ "$_i" -lt "$_np" ]; do
    if [ "${P_WHOLE[$_i]}" = "$EXT_WHOLE" ]; then
      EXT_PARTITIONS_LINE="$EXT_PARTITIONS_LINE ${P_IDX[$_i]}:${P_TYPE[$_i]}:${P_NAME[$_i]}:${P_ID[$_i]}"
      if [ "${P_TYPE[$_i]}" = "Apple_CoreStorage" ] && [ "${P_NAME[$_i]}" = "Ubuntu" ]; then
        UBUNTU_COUNT=$(( UBUNTU_COUNT + 1 ))
        UBUNTU_ID="${P_ID[$_i]}"; UBUNTU_INDEX="${P_IDX[$_i]}"
      fi
      if [ -n "$CAT_PHYS_ID" ] && [ "${P_ID[$_i]}" = "$CAT_PHYS_ID" ]; then
        CAT_PHYS_INDEX="${P_IDX[$_i]}"
      fi
      if [ -n "$MON_PHYS_ID" ] && [ "${P_ID[$_i]}" = "$MON_PHYS_ID" ]; then
        MON_PHYS_INDEX="${P_IDX[$_i]}"
      fi
    fi
    _i=$(( _i + 1 ))
  done

  # external1TB identity and free space from diskutil info on its
  # mount. Exactly one info call per inventory: the phase S
  # fingerprint re-verification is a second inventory.
  if [ ! -d "$EXTERNAL_MOUNT" ]; then
    LAYOUT_ERROR="$EXTERNAL_VOLUME_NAME is not mounted at $EXTERNAL_MOUNT"
    return
  fi
  _einfo=$(diskutil info "$EXTERNAL_MOUNT" 2>/dev/null) || _einfo=""
  if [ -z "$_einfo" ]; then
    LAYOUT_ERROR="diskutil cannot read $EXTERNAL_MOUNT"
    return
  fi
  _eid=$(info_field "$_einfo" "Device Identifier")
  _ewhole=$(info_field "$_einfo" "Part of Whole")
  EXT_LOCATION=$(info_field "$_einfo" "Device Location")
  EXT_FS=$(info_field "$_einfo" "File System Personality")
  EXT_UUID=$(info_field "$_einfo" "Volume UUID")
  EXT_SIZE_BYTES=$(mm_bytes_in "$(info_field "$_einfo" "Disk Size")")
  EXT_FREE_BYTES=$(mm_bytes_in "$(info_field "$_einfo" "Volume Free Space")")
  case "$EXT_SIZE_BYTES" in ''|*[!0-9]*) EXT_SIZE_BYTES=0 ;; esac
  case "$EXT_FREE_BYTES" in ''|*[!0-9]*) EXT_FREE_BYTES=0 ;; esac
  if [ "$EXT_FREE_BYTES" = 0 ]; then
    _kb=$(df -k "$EXTERNAL_MOUNT" 2>/dev/null | tail -1 | awk '{print $4}')
    case "$_kb" in ''|*[!0-9]*) : ;; *) EXT_FREE_BYTES=$(( _kb * 1024 )) ;; esac
  fi
  if [ "$_eid" != "$EXT_ID" ] || [ "$_ewhole" != "$EXT_WHOLE" ]; then
    LAYOUT_ERROR="$EXTERNAL_MOUNT reports ${_eid:-unknown} on ${_ewhole:-unknown}, but the partition table names $EXT_ID on $EXT_WHOLE"
    return
  fi

  if [ -n "$UBUNTU_ID" ]; then
    _uinfo=$(diskutil info "$UBUNTU_ID" 2>/dev/null) || _uinfo=""
    UBUNTU_SIZE_BYTES=$(mm_bytes_in "$(info_field "$_uinfo" "Disk Size")")
    case "$UBUNTU_SIZE_BYTES" in ''|*[!0-9]*) UBUNTU_SIZE_BYTES=0 ;; esac
  fi

  # Monterey route classification.
  if [ "$MON_COUNT" = 1 ]; then
    if [ -n "$MON_CONTAINER" ] && [ "$MON_CONTAINER" = "$CAT_CONTAINER" ]; then
      MON_ROUTE="catalina-container"
    elif [ -n "$MON_PHYS_ID" ] && [ -n "$MON_PHYS_INDEX" ]; then
      MON_ROUTE="own-container"
    else
      MON_ROUTE="ambiguous"
    fi
  elif [ "$MON_COUNT" -gt 1 ]; then
    MON_ROUTE="ambiguous"
  fi

  ORDER_LINE="external1TB $EXT_ID (index $EXT_INDEX)"
  if [ "$MON_ROUTE" = "own-container" ]; then
    ORDER_LINE="$ORDER_LINE -> Monterey container $MON_PHYS_ID/$MON_CONTAINER (index $MON_PHYS_INDEX)"
  fi
  ORDER_LINE="$ORDER_LINE -> Catalina container ${CAT_PHYS_ID:-unknown}/${CAT_CONTAINER:-unknown} (index ${CAT_PHYS_INDEX:-unknown}) -> Ubuntu ${UBUNTU_ID:-missing} (index ${UBUNTU_INDEX:-unknown})"

  if [ "$UBUNTU_COUNT" != 1 ]; then
    LAYOUT_ERROR="found $UBUNTU_COUNT Apple_CoreStorage partition(s) named Ubuntu on $EXT_WHOLE, expected exactly 1"
    return
  fi
  if [ "$CAT_COUNT" != 1 ]; then
    LAYOUT_ERROR="found $CAT_COUNT APFS volumes named $CATALINA_VOLUME_NAME, expected exactly 1"
    return
  fi
  if [ -z "$CAT_CONTAINER" ] || [ -z "$CAT_PHYS_ID" ] || [ -z "$CAT_PHYS_INDEX" ]; then
    LAYOUT_ERROR="Catalina APFS container for $CATALINA_VOLUME_NAME not identified on $EXT_WHOLE"
    return
  fi
  if [ "$EXT_SIZE_BYTES" = 0 ]; then
    LAYOUT_ERROR="cannot read $EXTERNAL_VOLUME_NAME size in bytes"
    return
  fi
  LAYOUT_OK=1
}

mm_layout_print() {
  echo "Layout on external disk ${EXT_WHOLE:-unknown}, partitions in order:$EXT_PARTITIONS_LINE"
  echo "Layout order: $ORDER_LINE"
  echo "external1TB: $EXT_ID on $EXT_WHOLE, ${EXT_FS:-unknown}, $(mm_gb_of "$EXT_SIZE_BYTES") GB ($EXT_SIZE_BYTES bytes), $(mm_gb_of "$EXT_FREE_BYTES") GB free ($EXT_FREE_BYTES bytes), location ${EXT_LOCATION:-unknown}, UUID ${EXT_UUID:-unknown}"
  echo "Catalina container: $CAT_CONTAINER (physical store $CAT_PHYS_ID), $(mm_gb_of "$CAT_CONTAINER_SIZE_BYTES") GB ceiling, $(mm_gb_of "$CAT_FREE_BYTES") GB free ($CAT_FREE_BYTES bytes), volume $CATALINA_VOLUME_NAME $CAT_VOLUME_ID"
  echo "Ubuntu/CoreStorage: $UBUNTU_ID, $(mm_gb_of "$UBUNTU_SIZE_BYTES") GB ($UBUNTU_SIZE_BYTES bytes) — never touched"
  if [ "$MON_COUNT" = 0 ]; then
    echo "Monterey volume: not provisioned"
  else
    echo "Monterey volume: $MON_VOLUME_ID in container ${MON_CONTAINER:-unknown} (route $MON_ROUTE, count $MON_COUNT), container $(mm_gb_of "$MON_CONTAINER_SIZE_BYTES") GB, $(mm_gb_of "$MON_FREE_BYTES") GB free ($MON_FREE_BYTES bytes)"
  fi
  echo "Internal disk: ${INTERNAL_WHOLE:-unknown} — never touched"
}

mm_space_state_completed() {
  [ -f "$STATE" ] && grep -q "SPACE_PHASE_COMPLETED" "$STATE" 2>/dev/null
}
mm_space_state_partial() {
  [ -f "$STATE" ] && grep -q "SPACE_PHASE_PARTIAL" "$STATE" 2>/dev/null
}

# Exact adjacent order for a provisioned Monterey own-container:
# external1TB -> Monterey container -> Catalina container -> Ubuntu.
mm_monterey_order_ok() {
  [ "$MON_ROUTE" = "own-container" ] && \
    [ "$MON_PHYS_INDEX" = $(( EXT_INDEX + 1 )) ] && \
    [ "$CAT_PHYS_INDEX" = $(( MON_PHYS_INDEX + 1 )) ] && \
    [ "$UBUNTU_INDEX" = $(( CAT_PHYS_INDEX + 1 )) ]
}

# Target-space gate for phases A and B. Sets TARGET_CONTAINER,
# SPACE_ROUTE, and FREE_GB (free GB on the target container).
# Floor reasoning is stated on every STOP. When the Monterey
# container is provisioned the floor targets it; when it is not and
# the Catalina container is below the floor, the STOP directs the
# owner to phase S first. A Monterey volume already in the Catalina
# container (legacy route) may proceed when that container meets
# the floor.
mm_space_gate_ab() {
  BOOT_CONTAINER="$CONTAINER"
  TARGET_CONTAINER="$CONTAINER"; SPACE_ROUTE="legacy"
  if [ "$LAYOUT_RECOGNIZED" = 1 ] && [ "$LAYOUT_OK" = 0 ]; then
    mm_fail "External disk layout is recognized but incomplete or ambiguous: $LAYOUT_ERROR. Order seen: $ORDER_LINE. Refusing to guess where Monterey space comes from. Nothing was changed."
  fi
  if [ "$LAYOUT_OK" = 1 ]; then
    # Boot-container identity: the layout's Catalina container must
    # be the container this Catalina system booted from. A mismatch
    # means the layout inventory is describing some other container
    # than the boot container, and no target or staging decision may
    # be taken from it.
    [ "$CAT_CONTAINER" = "$BOOT_CONTAINER" ] || mm_fail "Boot container mismatch: this Catalina system booted from container $BOOT_CONTAINER, but the external layout names $CAT_CONTAINER as the container holding $CATALINA_VOLUME_NAME. Refusing to take target or staging decisions from a layout that does not describe the boot container. Nothing was changed."
    echo "Gate boot-container: PASS (layout Catalina container $CAT_CONTAINER is the boot container)"
    CONTAINER="$CAT_CONTAINER"
    if [ "$MON_COUNT" -gt 1 ]; then
      mm_fail "Found $MON_COUNT volumes named '$TARGET_VOLUME'. Ambiguous target — refusing to pick one. Nothing was changed."
    fi
    case "$MON_ROUTE" in
      own-container)
        mm_monterey_order_ok || mm_fail "Monterey container $MON_CONTAINER is provisioned but not in the recorded adjacent position external1TB -> Monterey container -> Catalina container -> Ubuntu. Order seen: $ORDER_LINE (indices external1TB $EXT_INDEX, Monterey container ${MON_PHYS_INDEX:-unknown}, Catalina container $CAT_PHYS_INDEX, Ubuntu $UBUNTU_INDEX). Refusing to reuse a Monterey container outside the recorded layout. Nothing was changed."
        SPACE_ROUTE="space"; TARGET_CONTAINER="$MON_CONTAINER"
        FREE_GB=$(mm_gb_of "$MON_FREE_BYTES")
        echo "Space route: Monterey volume $MON_VOLUME_ID in its own container $MON_CONTAINER (phase S second-container route); floor targets that container."
        [ "$FREE_GB" -ge "$MIN_FREE_GB" ] || mm_fail "Free space ${FREE_GB} GB is below the ${MIN_FREE_GB} GB floor on the Monterey container $MON_CONTAINER ($MON_FREE_BYTES bytes free). Floor reasoning: Monterey install needs about 26 GB, the staged installer app about 12 GB, a future full (non-delta) update download about 12 GB, plus root-patch payloads, APFS snapshots, and swap on 4 GB RAM. Phase S will not shrink external1TB a second time; freeing space is an owner ruling. Nothing was changed."
        ;;
      catalina-container)
        SPACE_ROUTE="catalina-container"; TARGET_CONTAINER="$CAT_CONTAINER"
        FREE_GB=$(mm_gb_of "$CAT_FREE_BYTES")
        echo "Space route: Monterey volume $MON_VOLUME_ID already in the Catalina container $CAT_CONTAINER (legacy same-container route)."
        [ "$FREE_GB" -ge "$MIN_FREE_GB" ] || mm_fail "Free space ${FREE_GB} GB is below the ${MIN_FREE_GB} GB floor on the Catalina container $CAT_CONTAINER, and the Monterey volume already sits in that container, so phase S cannot add a second container for it. Floor reasoning: Monterey install needs about 26 GB, the staged installer app about 12 GB, a future full (non-delta) update download about 12 GB, plus root-patch payloads, APFS snapshots, and swap on 4 GB RAM. Freeing space is an owner ruling; this package never deletes user data to make room. Nothing was changed."
        ;;
      ambiguous)
        mm_fail "A volume named '$TARGET_VOLUME' exists but its container cannot be classified (container ${MON_CONTAINER:-unknown}, physical store ${MON_PHYS_ID:-unknown}). Ambiguous target — refusing. Nothing was changed."
        ;;
      *)
        SPACE_ROUTE="unprovisioned"; TARGET_CONTAINER="$CAT_CONTAINER"
        FREE_GB=$(mm_gb_of "$CAT_FREE_BYTES")
        if [ "$FREE_GB" -lt "$MIN_FREE_GB" ]; then
          mm_fail "Free space ${FREE_GB} GB is below the ${MIN_FREE_GB} GB floor on the Catalina container $CAT_CONTAINER ($CAT_FREE_BYTES bytes free), and no Monterey container is provisioned yet. Run phase S first: at the MontereyMigration menu choose S (space: shrink external1TB by 100 GB and create the Monterey container), then re-run this phase. Floor reasoning: Monterey install needs about 26 GB, the staged installer app about 12 GB, a future full (non-delta) update download about 12 GB, plus root-patch payloads, APFS snapshots, and swap on 4 GB RAM. Nothing was changed."
        fi
        echo "Space route: no Monterey volume yet; Catalina container $CAT_CONTAINER meets the floor, phase B will add the volume there (legacy same-container route)."
        ;;
    esac
  else
    # Layout not recognized (external disk not visible as the rig
    # layout): legacy floor on the boot container free space.
    case "$FREE_GB" in ''|*[!0-9]*) mm_fail "Cannot read free space on the target container. Nothing was changed." ;; esac
    [ "$FREE_GB" -ge "$MIN_FREE_GB" ] || mm_fail "Free space ${FREE_GB} GB is below the ${MIN_FREE_GB} GB floor on target container $CONTAINER. Run phase S first: at the MontereyMigration menu choose S (space: shrink external1TB by 100 GB and create the Monterey container), then re-run this phase. Floor reasoning: Monterey install needs about 26 GB, the staged installer app about 12 GB, a future full (non-delta) update download about 12 GB, plus root-patch payloads, APFS snapshots, and swap on 4 GB RAM. Free space or stop; this package never deletes user data to make room. Nothing was changed."
  fi
  echo "Gate free-space: PASS (${FREE_GB} GB free on target container $TARGET_CONTAINER, floor ${MIN_FREE_GB} GB)"
}

# Staging plan and staging free-space gate for phases A and B.
# $1 = phase letter. Sets WORK_DIR, INSTALLER_APP, OCLP_APP,
# INSTALL_TARGET, STAGING_ROUTE, STAGING_MOUNT, STAGING_FREE_BYTES,
# STAGING_REQUIRED_BYTES. Runs in the dry run, before ARM, on every
# route, and STOPs with figures when the actual staging filesystem
# cannot hold downloads still missing (phase A) plus both app
# expansions plus the margin. Space route stages on external1TB so
# the Catalina container (12 GB free on the rig) is never asked to
# hold about 25 GB; legacy route stages on the Catalina container,
# whose 60 GB floor exceeds the whole budget.
mm_staging_plan() {
  if [ "$SPACE_ROUTE" = "space" ]; then
    STAGING_ROUTE="external1TB"
    STAGING_MOUNT="$EXTERNAL_MOUNT"
    WORK_DIR="$EXTERNAL_MOUNT/MontereyMigrationWork"
    INSTALLER_APP="$EXTERNAL_MOUNT/Applications/Install macOS Monterey.app"
    OCLP_APP="$EXTERNAL_MOUNT/Applications/OpenCore-Patcher.app"
    INSTALL_TARGET="$EXTERNAL_MOUNT"
    STAGING_FREE_BYTES="$EXT_FREE_BYTES"
    [ -d "$EXTERNAL_MOUNT" ] && [ -w "$EXTERNAL_MOUNT" ] || mm_fail "Staging volume $EXTERNAL_VOLUME_NAME is not a writable mounted volume at $EXTERNAL_MOUNT. On the space route downloads and both staged apps go there, never on the Catalina container. Nothing was changed."
    if [ -e "$EXTERNAL_MOUNT/Applications" ] && [ ! -d "$EXTERNAL_MOUNT/Applications" ]; then
      mm_fail "$EXTERNAL_MOUNT/Applications exists and is not a folder; the staged apps cannot be installed there. Nothing was changed."
    fi
    echo "Staging route: external1TB ($EXTERNAL_MOUNT, $EXT_ID). Downloads, the Monterey installer app, and OpenCore-Patcher.app stage there; the Catalina container ($(mm_gb_of "$CAT_FREE_BYTES") GB free) receives no staging writes, only small logs and state."
  else
    STAGING_ROUTE="catalina-container"
    STAGING_MOUNT="/"
    INSTALL_TARGET="/"
    if [ "$LAYOUT_OK" = 1 ]; then
      STAGING_FREE_BYTES="$CAT_FREE_BYTES"
    else
      case "$FREE_GB" in ''|*[!0-9]*) STAGING_FREE_BYTES=0 ;; *) STAGING_FREE_BYTES=$(( FREE_GB * 1000000000 )) ;; esac
    fi
    echo "Staging route: Catalina container (legacy route, at or above the ${MIN_FREE_GB} GB floor). Downloads stage in the home work dir; both apps install to /Applications."
  fi
  # A pre-existing staging work dir may hold only this package's
  # artifacts. Anything else means the folder is not ours to write.
  if [ -d "$WORK_DIR" ]; then
    for _entry in "$WORK_DIR"/* "$WORK_DIR"/.[!.]*; do
      [ -e "$_entry" ] || continue
      case "${_entry##*/}" in
        OpenCore-Patcher.pkg|InstallAssistant.pkg|OpenCore-Patcher.pkg.part|InstallAssistant.pkg.part) : ;;
        *) mm_fail "Staging work dir $WORK_DIR already contains '${_entry##*/}', which is not a MontereyMigration artifact. Refusing to write into a folder that may hold owner data; move it aside or stop. Nothing was changed." ;;
      esac
    done
  elif [ -e "$WORK_DIR" ]; then
    mm_fail "Staging work dir path $WORK_DIR exists and is not a folder. Nothing was changed."
  fi
  STAGING_REQUIRED_BYTES=$(( STAGE_INSTALLER_APP_BYTES + STAGE_OCLP_APP_BYTES + STAGE_MARGIN_BYTES ))
  STAGING_MISSING_DOWNLOAD_BYTES=0
  if [ "$1" = "A" ]; then
    if [ ! -f "$WORK_DIR/OpenCore-Patcher.pkg" ] || [ "$(file_size "$WORK_DIR/OpenCore-Patcher.pkg")" != "$OCLP_SIZE" ]; then
      STAGING_MISSING_DOWNLOAD_BYTES=$(( STAGING_MISSING_DOWNLOAD_BYTES + OCLP_SIZE ))
    fi
    if [ ! -f "$WORK_DIR/InstallAssistant.pkg" ] || [ "$(file_size "$WORK_DIR/InstallAssistant.pkg")" != "$INSTALLER_SIZE" ]; then
      STAGING_MISSING_DOWNLOAD_BYTES=$(( STAGING_MISSING_DOWNLOAD_BYTES + INSTALLER_SIZE ))
    fi
    STAGING_REQUIRED_BYTES=$(( STAGING_REQUIRED_BYTES + STAGING_MISSING_DOWNLOAD_BYTES ))
  fi
  echo "Staging plan: work dir $WORK_DIR"
  echo "Staging plan: installer app $INSTALLER_APP (installer -target $INSTALL_TARGET)"
  echo "Staging plan: OpenCore-Patcher.app $OCLP_APP (installer -target $INSTALL_TARGET)"
  echo "Staging budget: downloads still missing $STAGING_MISSING_DOWNLOAD_BYTES bytes + installer app $STAGE_INSTALLER_APP_BYTES bytes + OpenCore-Patcher.app $STAGE_OCLP_APP_BYTES bytes + margin $STAGE_MARGIN_BYTES bytes = $STAGING_REQUIRED_BYTES bytes required on $STAGING_ROUTE; free there is $STAGING_FREE_BYTES bytes ($(mm_gb_of "$STAGING_FREE_BYTES") GB)."
  [ "$STAGING_FREE_BYTES" -ge "$STAGING_REQUIRED_BYTES" ] || mm_fail "Staging space insufficient on $STAGING_ROUTE ($STAGING_MOUNT): $STAGING_FREE_BYTES bytes free, $STAGING_REQUIRED_BYTES bytes required (downloads still missing $STAGING_MISSING_DOWNLOAD_BYTES + installer app $STAGE_INSTALLER_APP_BYTES + OpenCore-Patcher.app $STAGE_OCLP_APP_BYTES + margin $STAGE_MARGIN_BYTES). Refusing to start staging writes a volume cannot hold; on the space route staging never falls back to the Catalina container. Free space on the staging volume or stop; this package never deletes user data to make room. Nothing was changed."
  echo "Gate staging-space: PASS ($STAGING_FREE_BYTES bytes free on $STAGING_ROUTE, $STAGING_REQUIRED_BYTES bytes required)"
}
