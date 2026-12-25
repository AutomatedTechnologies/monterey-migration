# space.sh — 0.2.7 rig-layout inventory, space gate, staging plan.
# Sourced by lib/common.sh. Bash 3.2 / BSD clean.
#
# Rig reality (inventory read back 2026-12-20 02:04 EST; 0.2.0
# modelled a different disk and STOPped at the menu, nothing
# changed): Catalina 10.15.8 boots from the INTERNAL disk. The
# internal physical disk holds EFI plus one Apple_APFS partition
# whose synthesized container (about 60.5 GB ceiling, about 12.7 GB
# not allocated) holds Macintosh HD - Data, Preboot, Recovery, VM,
# and Macintosh HD mounted at /. There is no external Catalina
# volume and no APFS container on the external disk before phase S.
# The external 1 TB physical disk holds, in on-disk order: EFI, an
# Apple_CoreStorage partition named external1TB (about 949.9 GB),
# an Apple_Boot partition (134.2 MB), an Apple_CoreStorage
# partition named Ubuntu (about 49.9 GB), and a second Apple_Boot
# partition (134.2 MB). Each CoreStorage partition is a physical
# volume (PV) backing an encrypted, unlocked logical volume (LV)
# exported as a virtual disk: Apple_HFS external1TB (about
# 949.5 GB, mounted at /Volumes/external1TB) and Apple_HFS Ubuntu
# (about 49.5 GB). The Apple_Boot partitions are the CoreStorage
# booters belonging to those stacks; they are never written by
# name, and diskutil may move the external1TB booter automatically
# when its PV shrinks (see the resizePV/resizeStack text in
# diskutil(8)), so read-back accounts for both booters by count,
# size, and position instead of assuming one fixed slot.
#
# Phase S therefore shrinks the external1TB LV and its PV together
# by 100 GB and creates an APFS Monterey container/volume in the
# freed gap between the external1TB PV and the Ubuntu PV, with the
# single documented CoreStorage command
#   diskutil coreStorage resizeStack <LV-UUID> <PV-UUID> <bytes>B APFS Monterey 0b
# Plain diskutil resizeVolume on the LV is not used: the top-level
# verb resizes a journaled HFS+ partition, and the CoreStorage
# resizeVolume/resizeLV verb only frees space inside the logical
# volume group; neither shrinks the PV partition or creates a
# partition in the gap. resizeStack is documented to combine
# resizePV and resizeLV in the correct sequence, adjust the HFS
# filesystem, the partition below the PV, and the booter location,
# and optionally create new partitions filling the freed gap.
#
# Identification is by substance, never by hardcoded BSD name:
# diskutil list headers distinguish internal/external physical,
# virtual (CoreStorage LV), and synthesized (APFS container)
# disks, and partitions are read in on-disk order, which is not
# slice-number order on this rig (the first Apple_Boot slice
# number is higher than the Ubuntu slice number after it).
# Virtual-disk blocks carry "Logical Volume on <PV>" plus the LV
# UUID; diskutil coreStorage list must agree on LV UUID, PV UUID,
# disk identifiers, names, sizes, and unlocked encryption;
# diskutil apfs list must agree on the internal boot container,
# its physical store on the internal disk, and the volume mounted
# at /. Any disagreement is a layout STOP, not a guess.
#
# Conversion gate (0.2.5): rig evidence 2026-12-20 15:43 EST —
# phase S 0.2.2 resizeStack wedged 3h20 in an Apple daemon wait
# loop because external1TB CoreStorage encryption conversion was
# incomplete (Converting (forward), 4%) and no gate read
# Conversion Status. Controlled reboot cleared the wedge; the LV
# shrink was committed, the PV shrink and APFS creation were not.
# Phase S therefore requires Conversion Status Complete for the
# external1TB logical volume family in the dry run AND again in
# the pre-write fingerprint re-read. There is no override for
# conversion; the backup OVERRIDE is a separate gate.
#
# Completion path (0.2.5): the exact partial state above (marker
# present and bound, LV already shrunk to the about 849.5 GB
# class, PV still unshrunk about 949.9 GB, LVG free space about
# 100 GB, no Monterey partition, conversion Complete) is
# completed with the documented resizePV verb, not a second
# resizeStack: diskutil(8) resizePV resizes a physical volume,
# states a PV cannot ordinarily shrink unless the LVG has free
# space (e.g. by shrinking an overlying LV first — already
# done), changes the partition below the PV, moves the
# associated booter automatically, and optionally creates new
# partitions filling the newly-freed space from format/name/size
# triplets. resizeStack with the LV already at target size is
# not used: its size argument is the new LV size, a no-change
# LV resize may error, and it would re-enter the verb that
# wedged. resizePV on this rig is not rig-proven; the completion
# act is fail-closed with fingerprint, ARM, and read-back, and
# any mismatch is a partial STOP with no retry.
#
# Staging: phases A and B run only after Monterey is provisioned,
# and stage downloads and both apps on external1TB (work dir
# MontereyMigrationWork; phase B expands both pinned package
# payloads script-free with pkgutil --expand-full inside the work
# dir and places the verified apps under the external1TB
# Applications and Library folders — 0.2.7, after the 0.2.6
# package-script staging failure on the rig), never on the internal
# Catalina container with its about 12.7 GB free and never on the
# Monterey volume, which phase C requires empty or near-empty.
# The staging budget gate runs in the dry run before ARM.

SPACE_SHRINK_GB=100
SPACE_SHRINK_BYTES=100000000000
SPACE_EXT_MIN_FREE_GB=150
SPACE_EXT_MIN_FREE_BYTES=150000000000
EXTERNAL_VOLUME_NAME="external1TB"
EXTERNAL_MOUNT="${MONTEREY_EXTERNAL_MOUNT:-/Volumes/external1TB}"
UBUNTU_VOLUME_NAME="Ubuntu"
BOOT_VOLUME_NAME="Macintosh HD"

mm_gb_of() {
  case "${1:-}" in ''|*[!0-9]*) echo 0 ;; *) echo $(( $1 / 1000000000 )) ;; esac
}

mm_bytes_in() {
  # Two real shapes: coreStorage list "949900000000 B (949.9 GB)"
  # and diskutil info "949.5 GB (949500000000 Bytes)".
  printf '%s' "$1" | awk '{
    if ($1 ~ /^[0-9]+$/ && $2 == "B") { print $1; exit }
    if (match($0, /\([0-9]+/)) { print substr($0, RSTART + 1, RLENGTH - 1); exit }
    print "" }'
}

mm_trim() {
  printf '%s' "$1" | awk '{ sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, ""); print }'
}

mm_human_bytes() {
  printf '%s %s' "$1" "$2" | awk '{
    v = $1; gsub(/^[+*]/, "", v)
    mult = 1
    if ($2 == "KB") mult = 1000
    else if ($2 == "MB") mult = 1000000
    else if ($2 == "GB") mult = 1000000000
    else if ($2 == "TB") mult = 1000000000000
    printf "%.0f", v * mult }'
}

mm_within_bytes() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  case "$2" in ''|*[!0-9]*) return 1 ;; esac
  _d=$(( $1 - $2 )); [ "$_d" -lt 0 ] && _d=$(( -_d ))
  [ "$_d" -le "$3" ]
}

mm_classify_rest() {
  CL_TYPE=""; CL_NAME=""
  case "$1" in
    "GUID_partition_scheme"*) CL_TYPE="GUID_partition_scheme"; CL_NAME=$(mm_trim "${1#GUID_partition_scheme}") ;;
    "APFS Container Scheme"*) CL_TYPE="APFS Container Scheme"; CL_NAME=$(mm_trim "${1#APFS Container Scheme}") ;;
    "APFS Volume "*) CL_TYPE="APFS Volume"; CL_NAME="${1#APFS Volume }" ;;
    "APFS Snapshot "*) CL_TYPE="APFS Snapshot"; CL_NAME="${1#APFS Snapshot }" ;;
    "Apple_CoreStorage "*) CL_TYPE="Apple_CoreStorage"; CL_NAME="${1#Apple_CoreStorage }" ;;
    "Apple_APFS "*) CL_TYPE="Apple_APFS"; CL_NAME="${1#Apple_APFS }" ;;
    "Apple_Boot "*) CL_TYPE="Apple_Boot"; CL_NAME="${1#Apple_Boot }" ;;
    "Apple_HFS "*) CL_TYPE="Apple_HFS"; CL_NAME="${1#Apple_HFS }" ;;
    "EFI"|"EFI "*) CL_TYPE="EFI"; CL_NAME=$(mm_trim "${1#EFI}") ;;
    *) CL_TYPE="${1%% *}"; case "$1" in *" "*) CL_NAME="${1#* }" ;; esac ;;
  esac
}

mm_list_records() {
  printf '%s\n' "$1" | awk '
    /^\/dev\/disk[0-9]+ \(/ {
      whole = $1; sub(/^\/dev\//, "", whole)
      loc = $2; gsub(/[(),:]/, "", loc)
      form = $3; gsub(/[(),:]/, "", form)
      if (loc == "synthesized") { form = "synthesized" }
      else if (form != "physical" && form != "virtual") { form = "other" }
      print "H|" whole "|" loc "|" form
      lastid = ""; next }
    /^[[:space:]]*#[[:space:]]*:/ { next }
    /^[[:space:]]*[0-9]+:/ {
      idx = $1; sub(/:$/, "", idx); id = $NF
      sizeval = $(NF - 2); sizeunit = $(NF - 1); rest = ""
      for (i = 2; i <= NF - 3; i++) rest = rest (i > 2 ? " " : "") $i
      print "P|" whole "|" loc "|" form "|" idx "|" id "|" sizeval "|" sizeunit "|" rest
      lastid = id; next }
    {
      line = $0; sub(/^[[:space:]]+/, "", line); sub(/[[:space:]]+$/, "", line)
      if (line != "" && lastid != "") print "C|" whole "|" lastid "|" line }'
}

mm_apfs_records() {
  # Real diskutil apfs list shape (verified against published
  # output): "+-- Container disk1 <uuid>", then indented fields,
  # "+-< Physical Store disk0s2 <uuid>", "+-> Volume disk1s1
  # <uuid>", then "Name:" / "Mount Point:" fields. Leading "|"
  # tree bars appear on some lines and not others depending on
  # position, so they are stripped before matching.
  printf '%s\n' "$1" | awk '
    function bytes_of(line) {
      if (match(line, /[0-9]+ B/)) return substr(line, RSTART, RLENGTH - 2)
      return "" }
    function field_value(line) {
      sub(/^[^:]*:[[:space:]]*/, "", line); return line }
    {
      line = $0
      sub(/^[|[:space:]]+/, "", line)
      n = split(line, w, /[[:space:]]+/)
      if (w[1] == "+--" && w[2] == "Container" && w[3] ~ /^disk[0-9]+$/) {
        container = w[3]; vol = ""; next }
      if (line ~ /^APFS Container Reference:/) { container = w[4]; next }
      if (line ~ /^Size \(Capacity Ceiling\):/) {
        print "CEILING|" container "|" bytes_of(line); next }
      if (line ~ /^Capacity Not Allocated:/) {
        print "NOTALLOC|" container "|" bytes_of(line); next }
      if ((w[1] == "+-<" || w[1] == "+->") && w[2] == "Physical" && w[3] == "Store") {
        print "PHYS|" container "|" w[4]; next }
      if (w[1] == "+->" && w[2] == "Snapshot") { vol = ""; next }
      if (w[1] == "+->" && w[2] == "Volume" && w[3] ~ /^disk[0-9]+s[0-9]+$/) {
        vol = w[3]; next }
      if (line ~ /^Name:/ && vol != "") {
        name = field_value(line)
        sub(/ \(Case-insensitive\)$/, "", name)
        sub(/ \(Case-sensitive\)$/, "", name)
        print "VOLUME|" container "|" vol "|" name; next }
      if (line ~ /^Mount Point:/ && vol != "") {
        print "MOUNT|" container "|" vol "|" field_value(line); next }
    }'
}

mm_cs_records() {
  printf '%s\n' "$1" | awk '
    function isuuid(s) { return length(s) == 36 && s ~ /-/ }
    {
      line = $0
      sub(/^[[:space:]|]+/, "", line)
      n = split(line, w, /[[:space:]]+/)
      if (w[1] == "+--" || w[1] == "+-<" || w[1] == "+->") {
        if (w[2] == "Logical" && w[3] == "Volume" && w[4] == "Group" && isuuid(w[5])) {
          lvg = w[5]; section = "LVG"; owner = lvg
          print "CS|LVG|" lvg; next }
        if (w[2] == "Physical" && w[3] == "Volume" && isuuid(w[4])) {
          section = "PV"; owner = w[4]
          print "CS|PV|" lvg "|" owner; next }
        if (w[2] == "Logical" && w[3] == "Volume" && w[4] == "Family" && isuuid(w[5])) {
          section = "LVF"; owner = lvg; next }
        if (w[2] == "Logical" && w[3] == "Volume" && isuuid(w[4])) {
          section = "LV"; owner = w[4]
          print "CS|LV|" lvg "|" owner; next }
        next }
      if (section == "") next
      ci = index(line, ":")
      if (ci == 0) next
      key = substr(line, 1, ci - 1)
      value = substr(line, ci + 1)
      sub(/^[[:space:]]+/, "", value); sub(/[[:space:]]+$/, "", value)
      if (key == "Name" || key == "Status" || key == "Size" || \
          key == "Free Space" || key == "Index" || key == "Disk" || \
          key == "Size (Total)" || key == "LV Name" || \
          key == "Volume Name" || key == "Encryption Status" || \
          key == "Encryption Type" || key == "Content Hint" || \
          key == "Conversion Status" || key == "Conversion Progress")
        print "CS|FIELD|" section "|" owner "|" key "|" value }'
}

mm_space_state_completed() {
  [ -f "$STATE" ] && grep -q "SPACE_PHASE_COMPLETED" "$STATE" 2>/dev/null
}
mm_space_state_partial() {
  [ -f "$STATE" ] && grep -q "SPACE_PHASE_PARTIAL" "$STATE" 2>/dev/null
}

mm_marker_field() { # $1 marker file, $2 key; prints value or nothing
  [ -f "$1" ] || return 0
  awk -v k="$2=" '{ for (i = 1; i <= NF; i++) if (index($i, k) == 1) { print substr($i, length(k) + 1); exit } }' "$1" 2>/dev/null
}

# Conversion gate (0.2.5). $1 = context phrase for the STOP line.
# Requires the external1TB LVF Conversion Status to read exactly
# Complete. Converting, unreadable, or any other value STOPs in
# the dry run (and again pre-ARM), naming status and progress.
# No override exists for this gate.
mm_gate_conversion() {
  if [ "${EXT_CONVERSION_STATUS:-}" != "Complete" ]; then
    mm_fail "Gate conversion: STOP — external1TB CoreStorage encryption conversion is '${EXT_CONVERSION_STATUS:-unreadable}' (progress ${EXT_CONVERSION_PROGRESS:-unknown}), not Complete, $1. Resizing a CoreStorage stack whose encryption conversion is incomplete wedged phase S for 3h20 on this rig on 2026-12-20 (daemon wait loop, zero throughput, controlled reboot required); this gate exists so that cannot recur, and there is no override for it. Leave the volume unlocked on AC power, keep the machine awake (caffeinate -dimsu) and otherwise idle, and re-run phase S only when diskutil coreStorage list reports Conversion Status: Complete for external1TB. Conversion advances only while the volume is unlocked and the machine is awake; progress is whole percent. Nothing was changed."
  fi
  echo "Gate conversion: PASS (external1TB encryption conversion Complete, $1)"
}

mm_layout_inventory() {
  LAYOUT_OK=0; LAYOUT_RECOGNIZED=0; LAYOUT_ERROR=""
  INTERNAL_WHOLE=""; INTERNAL_SIG=""; INTERNAL_EFI_ID=""
  BOOT_CONTAINER=""; BOOT_VOLUME_ID=""; BOOT_VOLUME_NAME_SEEN=""
  BOOT_PHYS_ID=""; BOOT_CEILING_BYTES=0; BOOT_FREE_BYTES=0
  EXT_WHOLE=""; EXT_EFI_ID=""; EXT_SEQUENCE=""
  EXT_LV_ID=""; EXT_LV_UUID=""; EXT_LV_COUNT=0; EXT_LV_SIZE_BYTES=0
  EXT_PV_ID=""; EXT_PV_UUID=""; EXT_PV_INDEX=""; EXT_PV_SIZE_BYTES=0
  EXT_LVG_UUID=""; EXT_UUID=""; EXT_FS=""; EXT_LOCATION=""
  EXT_CONVERSION_STATUS=""; EXT_CONVERSION_PROGRESS=""
  EXT_LVG_FREE_BYTES=0; EXT_LVG_SIZE_BYTES=0
  UBUNTU_CONVERSION_STATUS=""; UBUNTU_CONVERSION_PROGRESS=""
  UBUNTU_LVG_FREE_BYTES=0
  EXT_FREE_BYTES=0; EXT_FREE_INFO_BYTES=0
  UBUNTU_LV_ID=""; UBUNTU_LV_UUID=""; UBUNTU_LV_COUNT=0
  UBUNTU_LV_SIZE_BYTES=0; UBUNTU_PV_ID=""; UBUNTU_PV_UUID=""
  UBUNTU_PV_INDEX=""; UBUNTU_PV_SIZE_BYTES=0; UBUNTU_LVG_UUID=""
  BOOTER_COUNT=0; BOOTER_SIG=""
  MON_COUNT=0; MON_VOLUME_ID=""; MON_CONTAINER=""; MON_PHYS_ID=""
  MON_PHYS_INDEX=""; MON_CEILING_BYTES=0; MON_FREE_BYTES=0
  INST_COUNT=0; INST_PART_ID=""; INST_PART_NAME=""; INST_PART_INDEX=""
  INST_PART_SIZE_BYTES=0
  MON_ROUTE="none"; ORDER_LINE=""; EXT_PARTITIONS_LINE=""

  _list=$(diskutil list 2>/dev/null) || _list=""
  _apfs=$(diskutil apfs list 2>/dev/null) || _apfs=""
  _cs=$(diskutil coreStorage list 2>/dev/null) || _cs=""
  if [ -z "$_list" ]; then LAYOUT_ERROR="diskutil list returned nothing"; return; fi

  _nh=0; _np=0
  while IFS='|' read -r _tag _a _b _c _d _e _f _g _h; do
    case "$_tag" in
      H) H_WHOLE[$_nh]="$_a"; H_LOC[$_nh]="$_b"; H_FORM[$_nh]="$_c"
         _nh=$(( _nh + 1 )) ;;
      P) P_WHOLE[$_np]="$_a"; P_LOC[$_np]="$_b"; P_FORM[$_np]="$_c"
         P_IDX[$_np]="$_d"; P_ID[$_np]="$_e"
         P_SIZE_HUMAN[$_np]="$_f $_g"
         P_SIZE_BYTES[$_np]=$(mm_human_bytes "$_f" "$_g")
         mm_classify_rest "$_h"
         P_TYPE[$_np]="$CL_TYPE"; P_NAME[$_np]="$CL_NAME"
         P_CONT[$_np]=""
         _np=$(( _np + 1 )) ;;
      C) _i=0
         while [ "$_i" -lt "$_np" ]; do
           if [ "${P_WHOLE[$_i]}" = "$_a" ] && [ "${P_ID[$_i]}" = "$_b" ]; then
             P_CONT[$_i]="${P_CONT[$_i]};$_c"
           fi
           _i=$(( _i + 1 ))
         done ;;
    esac
  done <<MMEOF
$(mm_list_records "$_list")
MMEOF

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
        V_MOUNT[$_nv]=""; _nv=$(( _nv + 1 )) ;;
      MOUNT)
        _i=0
        while [ "$_i" -lt "$_nv" ]; do
          if [ "${V_CONT[$_i]}" = "$_cont" ] && [ "${V_ID[$_i]}" = "$_a" ]; then
            V_MOUNT[$_i]="$_b"
          fi
          _i=$(( _i + 1 ))
        done ;;
    esac
  done <<MMEOF
$(mm_apfs_records "$_apfs")
MMEOF

  _ng=0; _npv=0; _nlv=0
  while IFS='|' read -r _tag _a _b _c _d _e; do
    case "$_tag" in
      CS)
        case "$_a" in
          LVG) G_UUID[$_ng]="$_b"; G_NAME[$_ng]=""; G_ENC[$_ng]=""
               G_CONV[$_ng]=""; G_FREE[$_ng]=0; G_SIZE[$_ng]=0
               _ng=$(( _ng + 1 )) ;;
          PV) PV_LVG[$_npv]="$_b"; PV_UUID[$_npv]="$_c"
              PV_DISK[$_npv]=""; PV_SIZE[$_npv]=0; _npv=$(( _npv + 1 )) ;;
          LV) LV_LVG[$_nlv]="$_b"; LV_UUID[$_nlv]="$_c"
              LV_DISK[$_nlv]=""; LV_SIZE[$_nlv]=0; LV_NAME[$_nlv]=""
              LV_VOLNAME[$_nlv]=""; LV_PROG[$_nlv]=""
              _nlv=$(( _nlv + 1 )) ;;
          FIELD)
            case "$_b:$_d" in
              LVG:Name)
                _i=0; while [ "$_i" -lt "$_ng" ]; do
                  [ "${G_UUID[$_i]}" = "$_c" ] && G_NAME[$_i]="$_e"
                  _i=$(( _i + 1 )); done ;;
              LVF:"Encryption Status")
                _i=0; while [ "$_i" -lt "$_ng" ]; do
                  [ "${G_UUID[$_i]}" = "$_c" ] && G_ENC[$_i]="$_e"
                  _i=$(( _i + 1 )); done ;;
              LVF:"Conversion Status")
                _i=0; while [ "$_i" -lt "$_ng" ]; do
                  [ "${G_UUID[$_i]}" = "$_c" ] && G_CONV[$_i]="$_e"
                  _i=$(( _i + 1 )); done ;;
              LVG:"Free Space"|LVG:Size)
                _i=0; while [ "$_i" -lt "$_ng" ]; do
                  if [ "${G_UUID[$_i]}" = "$_c" ]; then
                    if [ "$_d" = "Free Space" ]; then G_FREE[$_i]=$(mm_bytes_in "$_e")
                    else G_SIZE[$_i]=$(mm_bytes_in "$_e"); fi
                  fi
                  _i=$(( _i + 1 )); done ;;
              PV:Disk|PV:Size)
                _i=0; while [ "$_i" -lt "$_npv" ]; do
                  if [ "${PV_UUID[$_i]}" = "$_c" ]; then
                    if [ "$_d" = "Disk" ]; then PV_DISK[$_i]="$_e"
                    else PV_SIZE[$_i]=$(mm_bytes_in "$_e"); fi
                  fi
                  _i=$(( _i + 1 )); done ;;
              LV:Disk|LV:"Size (Total)"|LV:"LV Name"|LV:"Volume Name"|LV:"Conversion Progress")
                _i=0; while [ "$_i" -lt "$_nlv" ]; do
                  if [ "${LV_UUID[$_i]}" = "$_c" ]; then
                    case "$_d" in
                      Disk) LV_DISK[$_i]="$_e" ;;
                      "Size (Total)") LV_SIZE[$_i]=$(mm_bytes_in "$_e") ;;
                      "LV Name") LV_NAME[$_i]="$_e" ;;
                      "Volume Name") LV_VOLNAME[$_i]="$_e" ;;
                      "Conversion Progress") LV_PROG[$_i]="$_e" ;;
                    esac
                  fi
                  _i=$(( _i + 1 )); done ;;
            esac ;;
        esac ;;
    esac
  done <<MMEOF
$(mm_cs_records "$_cs")
MMEOF

  _i=0
  while [ "$_i" -lt "$_nv" ]; do
    if [ "${V_NAME[$_i]}" = "$TARGET_VOLUME" ]; then
      MON_COUNT=$(( MON_COUNT + 1 ))
      if [ "$MON_COUNT" = 1 ]; then
        MON_CONTAINER="${V_CONT[$_i]}"; MON_VOLUME_ID="${V_ID[$_i]}"
      fi
    fi
    if [ "${V_MOUNT[$_i]}" = "/" ]; then
      BOOT_CONTAINER="${V_CONT[$_i]}"; BOOT_VOLUME_ID="${V_ID[$_i]}"
      BOOT_VOLUME_NAME_SEEN="${V_NAME[$_i]}"
    fi
    _i=$(( _i + 1 ))
  done
  if [ "$MON_COUNT" -gt 1 ]; then MON_ROUTE="ambiguous"; fi

  _i=0
  while [ "$_i" -lt "$_nc" ]; do
    if [ -n "$BOOT_CONTAINER" ] && [ "${C_ID[$_i]}" = "$BOOT_CONTAINER" ]; then
      BOOT_CEILING_BYTES="${C_CEIL[$_i]}"; BOOT_FREE_BYTES="${C_FREE[$_i]}"
      BOOT_PHYS_ID="${C_PHYS[$_i]}"
    fi
    if [ -n "$MON_CONTAINER" ] && [ "${C_ID[$_i]}" = "$MON_CONTAINER" ]; then
      MON_CEILING_BYTES="${C_CEIL[$_i]}"; MON_FREE_BYTES="${C_FREE[$_i]}"
      MON_PHYS_ID="${C_PHYS[$_i]}"
    fi
    _i=$(( _i + 1 ))
  done
  case "$BOOT_CEILING_BYTES" in ''|*[!0-9]*) BOOT_CEILING_BYTES=0 ;; esac
  case "$BOOT_FREE_BYTES" in ''|*[!0-9]*) BOOT_FREE_BYTES=0 ;; esac
  case "$MON_CEILING_BYTES" in ''|*[!0-9]*) MON_CEILING_BYTES=0 ;; esac
  case "$MON_FREE_BYTES" in ''|*[!0-9]*) MON_FREE_BYTES=0 ;; esac

  _i=0
  while [ "$_i" -lt "$_np" ]; do
    if [ "${P_FORM[$_i]}" = "virtual" ]; then
      case "${P_CONT[$_i]}" in
        *";Logical Volume on "*)
          _pv=$(printf '%s' "${P_CONT[$_i]}" | awk -F';' '{
            for (j = 1; j <= NF; j++)
              if ($j ~ /^Logical Volume on /) { sub(/^Logical Volume on /, "", $j); print $j; exit } }')
          _lvuuid=$(printf '%s' "${P_CONT[$_i]}" | awk -F';' '{
            for (j = 1; j <= NF; j++)
              if (length($j) == 36 && $j ~ /-/) { print $j; exit } }')
          _unlocked=0
          case "${P_CONT[$_i]}" in *";Unlocked Encrypted"*) _unlocked=1 ;; esac
          if [ "${P_NAME[$_i]}" = "$EXTERNAL_VOLUME_NAME" ]; then
            EXT_LV_COUNT=$(( EXT_LV_COUNT + 1 ))
            EXT_LV_ID="${P_ID[$_i]}"; EXT_PV_ID="$_pv"
            EXT_LV_UUID="$_lvuuid"; EXT_LV_UNLOCKED=$_unlocked
            EXT_LV_TYPE="${P_TYPE[$_i]}"
          elif [ "${P_NAME[$_i]}" = "$UBUNTU_VOLUME_NAME" ]; then
            UBUNTU_LV_COUNT=$(( UBUNTU_LV_COUNT + 1 ))
            UBUNTU_LV_ID="${P_ID[$_i]}"; UBUNTU_PV_ID="$_pv"
            UBUNTU_LV_UUID="$_lvuuid"; UBUNTU_LV_UNLOCKED=$_unlocked
            UBUNTU_LV_TYPE="${P_TYPE[$_i]}"
          fi ;;
      esac
    fi
    _i=$(( _i + 1 ))
  done
  if [ "$EXT_LV_COUNT" != 1 ]; then
    LAYOUT_ERROR="found $EXT_LV_COUNT CoreStorage logical volume(s) named $EXTERNAL_VOLUME_NAME in diskutil list, expected exactly 1 (a plain HFS partition of that name is not the recorded rig layout)"
    return
  fi
  LAYOUT_RECOGNIZED=1
  if [ "$UBUNTU_LV_COUNT" != 1 ]; then
    LAYOUT_ERROR="found $UBUNTU_LV_COUNT CoreStorage logical volume(s) named $UBUNTU_VOLUME_NAME in diskutil list, expected exactly 1"
    return
  fi
  if [ "${EXT_LV_TYPE:-}" != "Apple_HFS" ] || [ "${UBUNTU_LV_TYPE:-}" != "Apple_HFS" ]; then
    LAYOUT_ERROR="logical volume types are ${EXT_LV_TYPE:-unknown} ($EXTERNAL_VOLUME_NAME) and ${UBUNTU_LV_TYPE:-unknown} ($UBUNTU_VOLUME_NAME), expected Apple_HFS for both"
    return
  fi
  if [ "${EXT_LV_UNLOCKED:-0}" != 1 ] || [ "${UBUNTU_LV_UNLOCKED:-0}" != 1 ]; then
    LAYOUT_ERROR="a CoreStorage logical volume does not report Unlocked Encrypted ($EXTERNAL_VOLUME_NAME unlocked=${EXT_LV_UNLOCKED:-0}, $UBUNTU_VOLUME_NAME unlocked=${UBUNTU_LV_UNLOCKED:-0}); refusing to plan surgery on a locked or unencrypted stack"
    return
  fi
  if [ -z "$EXT_LV_UUID" ] || [ -z "$UBUNTU_LV_UUID" ]; then
    LAYOUT_ERROR="a CoreStorage logical volume UUID is unreadable in diskutil list; the identity fingerprint would be incomplete"
    return
  fi

  _ext_pv_slot=-1; _ub_pv_slot=-1; _i=0
  while [ "$_i" -lt "$_np" ]; do
    [ "${P_ID[$_i]}" = "$EXT_PV_ID" ] && _ext_pv_slot=$_i
    [ "${P_ID[$_i]}" = "$UBUNTU_PV_ID" ] && _ub_pv_slot=$_i
    _i=$(( _i + 1 ))
  done
  if [ "$_ext_pv_slot" -lt 0 ] || [ "$_ub_pv_slot" -lt 0 ]; then
    LAYOUT_ERROR="a logical volume names a physical volume partition that diskutil list does not show ($EXTERNAL_VOLUME_NAME on ${EXT_PV_ID:-unknown}, $UBUNTU_VOLUME_NAME on ${UBUNTU_PV_ID:-unknown})"
    return
  fi
  EXT_WHOLE="${P_WHOLE[$_ext_pv_slot]}"
  EXT_PV_INDEX="${P_IDX[$_ext_pv_slot]}"
  UBUNTU_PV_INDEX="${P_IDX[$_ub_pv_slot]}"
  if [ "${P_WHOLE[$_ub_pv_slot]}" != "$EXT_WHOLE" ]; then
    LAYOUT_ERROR="$UBUNTU_VOLUME_NAME physical volume ${UBUNTU_PV_ID} is on ${P_WHOLE[$_ub_pv_slot]}, not the external disk $EXT_WHOLE holding $EXTERNAL_VOLUME_NAME"
    return
  fi
  if [ "${P_FORM[$_ext_pv_slot]}" != "physical" ] || [ "${P_LOC[$_ext_pv_slot]}" != "external" ]; then
    LAYOUT_ERROR="$EXTERNAL_VOLUME_NAME physical volume $EXT_PV_ID is on a ${P_LOC[$_ext_pv_slot]} ${P_FORM[$_ext_pv_slot]} disk ($EXT_WHOLE), expected an external physical disk"
    return
  fi
  if [ "${P_TYPE[$_ext_pv_slot]}" != "Apple_CoreStorage" ] || [ "${P_NAME[$_ext_pv_slot]}" != "$EXTERNAL_VOLUME_NAME" ]; then
    LAYOUT_ERROR="$EXTERNAL_VOLUME_NAME physical volume $EXT_PV_ID is ${P_TYPE[$_ext_pv_slot]} named '${P_NAME[$_ext_pv_slot]}', expected Apple_CoreStorage named $EXTERNAL_VOLUME_NAME"
    return
  fi
  if [ "${P_TYPE[$_ub_pv_slot]}" != "Apple_CoreStorage" ] || [ "${P_NAME[$_ub_pv_slot]}" != "$UBUNTU_VOLUME_NAME" ]; then
    LAYOUT_ERROR="$UBUNTU_VOLUME_NAME physical volume $UBUNTU_PV_ID is ${P_TYPE[$_ub_pv_slot]} named '${P_NAME[$_ub_pv_slot]}', expected Apple_CoreStorage named $UBUNTU_VOLUME_NAME"
    return
  fi

  _int_count=0; _i=0
  while [ "$_i" -lt "$_nh" ]; do
    if [ "${H_LOC[$_i]}" = "internal" ] && [ "${H_FORM[$_i]}" = "physical" ]; then
      _int_count=$(( _int_count + 1 )); INTERNAL_WHOLE="${H_WHOLE[$_i]}"
    fi
    _i=$(( _i + 1 ))
  done
  if [ "$_int_count" != 1 ]; then
    LAYOUT_ERROR="found $_int_count internal physical disk(s) in diskutil list, expected exactly 1"
    return
  fi
  if [ "$EXT_WHOLE" = "$INTERNAL_WHOLE" ]; then
    LAYOUT_ERROR="external data disk $EXT_WHOLE is also the internal disk; refusing"
    return
  fi
  _int_seq=""; _i=0
  while [ "$_i" -lt "$_np" ]; do
    if [ "${P_WHOLE[$_i]}" = "$INTERNAL_WHOLE" ] && [ "${P_FORM[$_i]}" = "physical" ]; then
      INTERNAL_SIG="$INTERNAL_SIG ${P_IDX[$_i]}:${P_TYPE[$_i]}:${P_NAME[$_i]}:${P_SIZE_HUMAN[$_i]}"
      case "${P_TYPE[$_i]}" in
        GUID_partition_scheme) : ;;
        EFI) _int_seq="$_int_seq EFI"; INTERNAL_EFI_ID="${P_ID[$_i]}" ;;
        Apple_APFS) _int_seq="$_int_seq APFS:${P_ID[$_i]}" ;;
        *) _int_seq="$_int_seq OTHER:${P_TYPE[$_i]}:${P_NAME[$_i]}" ;;
      esac
    fi
    _i=$(( _i + 1 ))
  done

  if [ -z "$BOOT_CONTAINER" ] || [ -z "$BOOT_VOLUME_ID" ]; then
    LAYOUT_ERROR="no APFS volume mounted at / is visible in diskutil apfs list; the Catalina boot container cannot be identified"
    return
  fi
  if [ -n "${CONTAINER:-}" ] && [ "$CONTAINER" != "$BOOT_CONTAINER" ]; then
    LAYOUT_ERROR="boot container mismatch: diskutil info / names container $CONTAINER, but the volume mounted at / ($BOOT_VOLUME_ID) is in container $BOOT_CONTAINER"
    return
  fi
  if [ "$BOOT_VOLUME_NAME_SEEN" != "$BOOT_VOLUME_NAME" ]; then
    LAYOUT_ERROR="volume mounted at / is named '$BOOT_VOLUME_NAME_SEEN', expected '$BOOT_VOLUME_NAME' (Catalina on the internal disk)"
    return
  fi
  if [ "$_int_seq" != " EFI APFS:$BOOT_PHYS_ID" ]; then
    LAYOUT_ERROR="internal disk $INTERNAL_WHOLE partition sequence is '${_int_seq# }', expected 'EFI APFS:$BOOT_PHYS_ID' (EFI plus the boot container physical store, nothing else)"
    return
  fi
  _boot_ceil_gb=$(mm_gb_of "$BOOT_CEILING_BYTES")
  if [ "$_boot_ceil_gb" -lt 50 ] || [ "$_boot_ceil_gb" -gt 70 ]; then
    LAYOUT_ERROR="internal boot container $BOOT_CONTAINER ceiling is ${_boot_ceil_gb} GB ($BOOT_CEILING_BYTES bytes), outside the recorded about 60.5 GB class"
    return
  fi
  _binfo=$(diskutil info / 2>/dev/null) || _binfo=""
  if [ -z "$_binfo" ]; then
    LAYOUT_ERROR="diskutil cannot read the boot volume /"
    return
  fi
  if [ "$(info_field "$_binfo" "APFS Container")" != "$BOOT_CONTAINER" ] || \
     [ "$(info_field "$_binfo" "Device Identifier")" != "$BOOT_VOLUME_ID" ] || \
     [ "$(info_field "$_binfo" "Device Location")" != "Internal" ]; then
    LAYOUT_ERROR="diskutil info / disagrees with the APFS inventory (container $(info_field "$_binfo" "APFS Container"), device $(info_field "$_binfo" "Device Identifier"), location $(info_field "$_binfo" "Device Location"); expected container $BOOT_CONTAINER, device $BOOT_VOLUME_ID, Internal)"
    return
  fi

  _ext_cs_count=0; _ub_cs_count=0; _apfs_part_count=0; _apfs_part_id=""
  _i=0
  while [ "$_i" -lt "$_np" ]; do
    if [ "${P_WHOLE[$_i]}" = "$EXT_WHOLE" ] && [ "${P_FORM[$_i]}" = "physical" ]; then
      EXT_PARTITIONS_LINE="$EXT_PARTITIONS_LINE ${P_IDX[$_i]}:${P_TYPE[$_i]}:${P_NAME[$_i]}:${P_SIZE_HUMAN[$_i]}:${P_ID[$_i]}"
      case "${P_TYPE[$_i]}" in
        GUID_partition_scheme) : ;;
        EFI) EXT_SEQUENCE="$EXT_SEQUENCE EFI"; EXT_EFI_ID="${P_ID[$_i]}" ;;
        Apple_Boot)
          EXT_SEQUENCE="$EXT_SEQUENCE BOOT"
          BOOTER_COUNT=$(( BOOTER_COUNT + 1 ))
          BOOTER_SIG="$BOOTER_SIG ${P_NAME[$_i]}:${P_SIZE_HUMAN[$_i]}" ;;
        Apple_CoreStorage)
          EXT_SEQUENCE="$EXT_SEQUENCE CS:${P_NAME[$_i]}"
          [ "${P_NAME[$_i]}" = "$EXTERNAL_VOLUME_NAME" ] && _ext_cs_count=$(( _ext_cs_count + 1 ))
          [ "${P_NAME[$_i]}" = "$UBUNTU_VOLUME_NAME" ] && _ub_cs_count=$(( _ub_cs_count + 1 )) ;;
        Apple_APFS)
          EXT_SEQUENCE="$EXT_SEQUENCE APFS"
          _apfs_part_count=$(( _apfs_part_count + 1 ))
          _apfs_part_id="${P_ID[$_i]}"; MON_PHYS_INDEX="${P_IDX[$_i]}" ;;
        Apple_HFS)
          # The only plain HFS partition this package recognizes
          # on the external disk is its own installer-media
          # partition (0.2.6), named MontereyInstaller before
          # createinstallmedia and Install macOS Monterey after
          # it. Any other HFS partition is OTHER and STOPs.
          case "${P_NAME[$_i]}" in
            "$INSTALLER_PART_NAME"|"$INSTALLER_MEDIA_NAME")
              EXT_SEQUENCE="$EXT_SEQUENCE INSTALLER"
              INST_COUNT=$(( INST_COUNT + 1 ))
              INST_PART_ID="${P_ID[$_i]}"; INST_PART_NAME="${P_NAME[$_i]}"
              INST_PART_INDEX="${P_IDX[$_i]}"
              INST_PART_SIZE_BYTES="${P_SIZE_BYTES[$_i]}" ;;
            *) EXT_SEQUENCE="$EXT_SEQUENCE OTHER:${P_TYPE[$_i]}:${P_NAME[$_i]}" ;;
          esac ;;
        *) EXT_SEQUENCE="$EXT_SEQUENCE OTHER:${P_TYPE[$_i]}:${P_NAME[$_i]}" ;;
      esac
    fi
    _i=$(( _i + 1 ))
  done
  EXT_SEQUENCE=$(mm_trim "$EXT_SEQUENCE")
  if [ "$_ext_cs_count" != 1 ] || [ "$_ub_cs_count" != 1 ]; then
    LAYOUT_ERROR="external disk $EXT_WHOLE holds $_ext_cs_count Apple_CoreStorage partition(s) named $EXTERNAL_VOLUME_NAME and $_ub_cs_count named $UBUNTU_VOLUME_NAME, expected exactly 1 each. Sequence seen: $EXT_SEQUENCE"
    return
  fi
  _seq_kind=""
  case "$EXT_SEQUENCE" in
    "EFI CS:$EXTERNAL_VOLUME_NAME BOOT CS:$UBUNTU_VOLUME_NAME BOOT")
      _seq_kind="pre" ;;
    "EFI CS:$EXTERNAL_VOLUME_NAME APFS BOOT CS:$UBUNTU_VOLUME_NAME BOOT"|\
    "EFI CS:$EXTERNAL_VOLUME_NAME BOOT APFS CS:$UBUNTU_VOLUME_NAME BOOT"|\
    "EFI CS:$EXTERNAL_VOLUME_NAME APFS INSTALLER BOOT CS:$UBUNTU_VOLUME_NAME BOOT"|\
    "EFI CS:$EXTERNAL_VOLUME_NAME BOOT APFS INSTALLER CS:$UBUNTU_VOLUME_NAME BOOT")
      _seq_kind="post" ;;
  esac

  if [ "$MON_COUNT" = 1 ]; then
    if [ "$MON_CONTAINER" = "$BOOT_CONTAINER" ]; then
      MON_ROUTE="internal-container"
    elif [ -n "$MON_PHYS_ID" ] && [ "$MON_PHYS_ID" = "$_apfs_part_id" ] && [ "$_apfs_part_count" = 1 ]; then
      MON_ROUTE="own-container"
    else
      MON_ROUTE="ambiguous"
    fi
  elif [ "$MON_COUNT" = 0 ] && [ "$_apfs_part_count" -gt 0 ]; then
    MON_ROUTE="ambiguous"
  fi
  ORDER_LINE="internal $INTERNAL_WHOLE: EFI -> boot container $BOOT_PHYS_ID/$BOOT_CONTAINER; external $EXT_WHOLE sequence: $EXT_SEQUENCE"
  if [ -z "$_seq_kind" ]; then
    LAYOUT_ERROR="external disk $EXT_WHOLE partition sequence is '$EXT_SEQUENCE', expected 'EFI CS:$EXTERNAL_VOLUME_NAME BOOT CS:$UBUNTU_VOLUME_NAME BOOT' before phase S, that sequence with one APFS Monterey partition between the $EXTERNAL_VOLUME_NAME and $UBUNTU_VOLUME_NAME physical volumes after it, or the same with this package's JHFS+ installer partition (INSTALLER) immediately after the APFS partition after phase B"
    return
  fi
  if [ "$_seq_kind" = "post" ] && [ "$MON_ROUTE" != "own-container" ]; then
    LAYOUT_ERROR="an APFS partition exists on external disk $EXT_WHOLE but the Monterey volume state is route $MON_ROUTE (count $MON_COUNT); refusing to call this provisioned or to shrink anything"
    return
  fi
  if [ "$_seq_kind" = "pre" ] && [ "$MON_ROUTE" = "own-container" ]; then
    LAYOUT_ERROR="Monterey volume claims an external container but no APFS partition exists on external disk $EXT_WHOLE; ambiguous"
    return
  fi

  _ext_pv_slot_cs=-1; _ext_lv_slot_cs=-1; _ub_pv_slot_cs=-1; _ub_lv_slot_cs=-1
  _i=0
  while [ "$_i" -lt "$_npv" ]; do
    [ "${PV_DISK[$_i]}" = "$EXT_PV_ID" ] && _ext_pv_slot_cs=$_i
    [ "${PV_DISK[$_i]}" = "$UBUNTU_PV_ID" ] && _ub_pv_slot_cs=$_i
    _i=$(( _i + 1 ))
  done
  _i=0
  while [ "$_i" -lt "$_nlv" ]; do
    [ "${LV_DISK[$_i]}" = "$EXT_LV_ID" ] && _ext_lv_slot_cs=$_i
    [ "${LV_DISK[$_i]}" = "$UBUNTU_LV_ID" ] && _ub_lv_slot_cs=$_i
    _i=$(( _i + 1 ))
  done
  if [ "$_ext_pv_slot_cs" -lt 0 ] || [ "$_ext_lv_slot_cs" -lt 0 ] || \
     [ "$_ub_pv_slot_cs" -lt 0 ] || [ "$_ub_lv_slot_cs" -lt 0 ]; then
    LAYOUT_ERROR="diskutil coreStorage list does not show both stacks (external1TB PV $EXT_PV_ID / LV $EXT_LV_ID, Ubuntu PV $UBUNTU_PV_ID / LV $UBUNTU_LV_ID)"
    return
  fi
  EXT_PV_UUID="${PV_UUID[$_ext_pv_slot_cs]}"
  EXT_LVG_UUID="${PV_LVG[$_ext_pv_slot_cs]}"
  UBUNTU_PV_UUID="${PV_UUID[$_ub_pv_slot_cs]}"
  UBUNTU_LVG_UUID="${PV_LVG[$_ub_pv_slot_cs]}"
  if [ "${LV_LVG[$_ext_lv_slot_cs]}" != "$EXT_LVG_UUID" ] || \
     [ "${LV_LVG[$_ub_lv_slot_cs]}" != "$UBUNTU_LVG_UUID" ] || \
     [ "$EXT_LVG_UUID" = "$UBUNTU_LVG_UUID" ]; then
    LAYOUT_ERROR="CoreStorage volume groups do not pair each physical volume with its own logical volume (external1TB LVG $EXT_LVG_UUID, Ubuntu LVG $UBUNTU_LVG_UUID)"
    return
  fi
  if [ "${LV_UUID[$_ext_lv_slot_cs]}" != "$EXT_LV_UUID" ] || \
     [ "${LV_UUID[$_ub_lv_slot_cs]}" != "$UBUNTU_LV_UUID" ]; then
    LAYOUT_ERROR="CoreStorage logical volume UUIDs disagree between diskutil list and diskutil coreStorage list (external1TB ${LV_UUID[$_ext_lv_slot_cs]} vs $EXT_LV_UUID, Ubuntu ${LV_UUID[$_ub_lv_slot_cs]} vs $UBUNTU_LV_UUID)"
    return
  fi
  _ext_pv_in_lvg=0; _ext_lv_in_lvg=0; _ub_pv_in_lvg=0; _ub_lv_in_lvg=0
  _i=0
  while [ "$_i" -lt "$_npv" ]; do
    [ "${PV_LVG[$_i]}" = "$EXT_LVG_UUID" ] && _ext_pv_in_lvg=$(( _ext_pv_in_lvg + 1 ))
    [ "${PV_LVG[$_i]}" = "$UBUNTU_LVG_UUID" ] && _ub_pv_in_lvg=$(( _ub_pv_in_lvg + 1 ))
    _i=$(( _i + 1 ))
  done
  _i=0
  while [ "$_i" -lt "$_nlv" ]; do
    [ "${LV_LVG[$_i]}" = "$EXT_LVG_UUID" ] && _ext_lv_in_lvg=$(( _ext_lv_in_lvg + 1 ))
    [ "${LV_LVG[$_i]}" = "$UBUNTU_LVG_UUID" ] && _ub_lv_in_lvg=$(( _ub_lv_in_lvg + 1 ))
    _i=$(( _i + 1 ))
  done
  if [ "$_ext_pv_in_lvg" != 1 ] || [ "$_ext_lv_in_lvg" != 1 ] || \
     [ "$_ub_pv_in_lvg" != 1 ] || [ "$_ub_lv_in_lvg" != 1 ]; then
    LAYOUT_ERROR="a CoreStorage group is not a simple one-PV one-LV stack (external1TB $_ext_pv_in_lvg PV / $_ext_lv_in_lvg LV, Ubuntu $_ub_pv_in_lvg PV / $_ub_lv_in_lvg LV); refusing resizeStack on a complex stack"
    return
  fi
  _ext_enc=""; _ub_enc=""; _i=0
  while [ "$_i" -lt "$_ng" ]; do
    [ "${G_UUID[$_i]}" = "$EXT_LVG_UUID" ] && _ext_enc="${G_ENC[$_i]}"
    [ "${G_UUID[$_i]}" = "$UBUNTU_LVG_UUID" ] && _ub_enc="${G_ENC[$_i]}"
    _i=$(( _i + 1 ))
  done
  if [ "$_ext_enc" != "Unlocked" ] || [ "$_ub_enc" != "Unlocked" ]; then
    LAYOUT_ERROR="CoreStorage encryption status is '${_ext_enc:-unknown}' (external1TB) and '${_ub_enc:-unknown}' (Ubuntu), expected Unlocked for both"
    return
  fi
  _i=0
  while [ "$_i" -lt "$_ng" ]; do
    if [ "${G_UUID[$_i]}" = "$EXT_LVG_UUID" ]; then
      EXT_CONVERSION_STATUS="${G_CONV[$_i]}"
      EXT_LVG_FREE_BYTES="${G_FREE[$_i]}"; EXT_LVG_SIZE_BYTES="${G_SIZE[$_i]}"
    fi
    if [ "${G_UUID[$_i]}" = "$UBUNTU_LVG_UUID" ]; then
      UBUNTU_CONVERSION_STATUS="${G_CONV[$_i]}"
      UBUNTU_LVG_FREE_BYTES="${G_FREE[$_i]}"
    fi
    _i=$(( _i + 1 ))
  done
  EXT_CONVERSION_PROGRESS="${LV_PROG[$_ext_lv_slot_cs]}"
  UBUNTU_CONVERSION_PROGRESS="${LV_PROG[$_ub_lv_slot_cs]}"
  case "$EXT_LVG_FREE_BYTES" in ''|*[!0-9]*) EXT_LVG_FREE_BYTES=0 ;; esac
  case "$EXT_LVG_SIZE_BYTES" in ''|*[!0-9]*) EXT_LVG_SIZE_BYTES=0 ;; esac
  case "$UBUNTU_LVG_FREE_BYTES" in ''|*[!0-9]*) UBUNTU_LVG_FREE_BYTES=0 ;; esac
  if [ "${LV_VOLNAME[$_ext_lv_slot_cs]}" != "$EXTERNAL_VOLUME_NAME" ] || \
     [ "${LV_VOLNAME[$_ub_lv_slot_cs]}" != "$UBUNTU_VOLUME_NAME" ]; then
    LAYOUT_ERROR="CoreStorage volume names are '${LV_VOLNAME[$_ext_lv_slot_cs]}' and '${LV_VOLNAME[$_ub_lv_slot_cs]}', expected $EXTERNAL_VOLUME_NAME and $UBUNTU_VOLUME_NAME"
    return
  fi

  if [ ! -d "$EXTERNAL_MOUNT" ]; then
    LAYOUT_ERROR="$EXTERNAL_VOLUME_NAME is not mounted at $EXTERNAL_MOUNT"
    return
  fi
  _einfo=$(diskutil info "$EXTERNAL_MOUNT" 2>/dev/null) || _einfo=""
  _epvinfo=$(diskutil info "$EXT_PV_ID" 2>/dev/null) || _epvinfo=""
  _upvinfo=$(diskutil info "$UBUNTU_PV_ID" 2>/dev/null) || _upvinfo=""
  _ulvinfo=$(diskutil info "$UBUNTU_LV_ID" 2>/dev/null) || _ulvinfo=""
  if [ -z "$_einfo" ] || [ -z "$_epvinfo" ] || [ -z "$_upvinfo" ] || [ -z "$_ulvinfo" ]; then
    LAYOUT_ERROR="diskutil info cannot read one of $EXTERNAL_MOUNT, $EXT_PV_ID, $UBUNTU_PV_ID, $UBUNTU_LV_ID"
    return
  fi
  EXT_LOCATION=$(info_field "$_einfo" "Device Location")
  EXT_FS=$(info_field "$_einfo" "File System Personality")
  EXT_UUID=$(info_field "$_einfo" "Volume UUID")
  EXT_LV_SIZE_BYTES=$(mm_bytes_in "$(info_field "$_einfo" "Disk Size")")
  EXT_FREE_INFO_BYTES=$(mm_bytes_in "$(info_field "$_einfo" "Volume Free Space")")
  EXT_PV_SIZE_BYTES=$(mm_bytes_in "$(info_field "$_epvinfo" "Disk Size")")
  UBUNTU_PV_SIZE_BYTES=$(mm_bytes_in "$(info_field "$_upvinfo" "Disk Size")")
  UBUNTU_LV_SIZE_BYTES=$(mm_bytes_in "$(info_field "$_ulvinfo" "Disk Size")")
  case "$EXT_LV_SIZE_BYTES" in ''|*[!0-9]*) EXT_LV_SIZE_BYTES=0 ;; esac
  case "$EXT_FREE_INFO_BYTES" in ''|*[!0-9]*) EXT_FREE_INFO_BYTES=0 ;; esac
  case "$EXT_PV_SIZE_BYTES" in ''|*[!0-9]*) EXT_PV_SIZE_BYTES=0 ;; esac
  case "$UBUNTU_PV_SIZE_BYTES" in ''|*[!0-9]*) UBUNTU_PV_SIZE_BYTES=0 ;; esac
  case "$UBUNTU_LV_SIZE_BYTES" in ''|*[!0-9]*) UBUNTU_LV_SIZE_BYTES=0 ;; esac
  if [ "$(info_field "$_einfo" "Device Identifier")" != "$EXT_LV_ID" ] || \
     [ "$(info_field "$_einfo" "Volume Name")" != "$EXTERNAL_VOLUME_NAME" ]; then
    LAYOUT_ERROR="$EXTERNAL_MOUNT reports device $(info_field "$_einfo" "Device Identifier") named '$(info_field "$_einfo" "Volume Name")', expected logical volume $EXT_LV_ID named $EXTERNAL_VOLUME_NAME"
    return
  fi
  if [ "$(info_field "$_epvinfo" "Device Identifier")" != "$EXT_PV_ID" ] || \
     [ "$(info_field "$_epvinfo" "Part of Whole")" != "$EXT_WHOLE" ] || \
     [ "$(info_field "$_epvinfo" "Device Location")" != "External" ]; then
    LAYOUT_ERROR="external1TB physical volume info disagrees (device $(info_field "$_epvinfo" "Device Identifier"), whole $(info_field "$_epvinfo" "Part of Whole"), location $(info_field "$_epvinfo" "Device Location"); expected $EXT_PV_ID on $EXT_WHOLE, External)"
    return
  fi
  if [ "$(info_field "$_upvinfo" "Device Identifier")" != "$UBUNTU_PV_ID" ] || \
     [ "$(info_field "$_upvinfo" "Part of Whole")" != "$EXT_WHOLE" ] || \
     [ "$(info_field "$_upvinfo" "Device Location")" != "External" ] || \
     [ "$(info_field "$_ulvinfo" "Device Identifier")" != "$UBUNTU_LV_ID" ]; then
    LAYOUT_ERROR="Ubuntu stack info disagrees with the layout inventory (PV $UBUNTU_PV_ID on $EXT_WHOLE, LV $UBUNTU_LV_ID expected)"
    return
  fi
  if [ "$EXT_LV_SIZE_BYTES" = 0 ] || [ "$EXT_PV_SIZE_BYTES" = 0 ] || \
     [ "$UBUNTU_PV_SIZE_BYTES" = 0 ] || [ "$UBUNTU_LV_SIZE_BYTES" = 0 ]; then
    LAYOUT_ERROR="a stack size is unreadable in bytes (external1TB LV $EXT_LV_SIZE_BYTES, PV $EXT_PV_SIZE_BYTES; Ubuntu LV $UBUNTU_LV_SIZE_BYTES, PV $UBUNTU_PV_SIZE_BYTES)"
    return
  fi
  if ! mm_within_bytes "${PV_SIZE[$_ext_pv_slot_cs]}" "$EXT_PV_SIZE_BYTES" 2000000000 || \
     ! mm_within_bytes "${LV_SIZE[$_ext_lv_slot_cs]}" "$EXT_LV_SIZE_BYTES" 2000000000 || \
     ! mm_within_bytes "${PV_SIZE[$_ub_pv_slot_cs]}" "$UBUNTU_PV_SIZE_BYTES" 2000000000 || \
     ! mm_within_bytes "${LV_SIZE[$_ub_lv_slot_cs]}" "$UBUNTU_LV_SIZE_BYTES" 2000000000; then
    LAYOUT_ERROR="CoreStorage stack sizes disagree with diskutil info sizes beyond rounding (external1TB PV ${PV_SIZE[$_ext_pv_slot_cs]} vs $EXT_PV_SIZE_BYTES, LV ${LV_SIZE[$_ext_lv_slot_cs]} vs $EXT_LV_SIZE_BYTES; Ubuntu PV ${PV_SIZE[$_ub_pv_slot_cs]} vs $UBUNTU_PV_SIZE_BYTES, LV ${LV_SIZE[$_ub_lv_slot_cs]} vs $UBUNTU_LV_SIZE_BYTES)"
    return
  fi
  _dfkb=$(df -k "$EXTERNAL_MOUNT" 2>/dev/null | tail -1 | awk '{print $4}')
  case "$_dfkb" in
    ''|*[!0-9]*)
      LAYOUT_ERROR="df cannot read free space on $EXTERNAL_MOUNT"
      return ;;
  esac
  EXT_FREE_BYTES=$(( _dfkb * 1024 ))
  LAYOUT_OK=1
}

mm_layout_print() {
  echo "Internal disk ${INTERNAL_WHOLE:-unknown} (physical): EFI ${INTERNAL_EFI_ID:-unknown}, boot APFS container ${BOOT_CONTAINER:-unknown} (physical store ${BOOT_PHYS_ID:-unknown}), $(mm_gb_of "$BOOT_CEILING_BYTES") GB ceiling ($BOOT_CEILING_BYTES bytes), $(mm_gb_of "$BOOT_FREE_BYTES") GB not allocated ($BOOT_FREE_BYTES bytes), boot volume ${BOOT_VOLUME_NAME_SEEN:-unknown} ${BOOT_VOLUME_ID:-unknown} mounted at / — Catalina internal, never resized"
  echo "External disk ${EXT_WHOLE:-unknown} (physical), partitions in on-disk order:${EXT_PARTITIONS_LINE:- unreadable}"
  echo "Layout order: ${ORDER_LINE:-unreadable}"
  echo "external1TB: logical volume ${EXT_LV_ID:-unknown} (UUID ${EXT_LV_UUID:-unknown}) on physical volume ${EXT_PV_ID:-unknown} (UUID ${EXT_PV_UUID:-unknown}, index ${EXT_PV_INDEX:-unknown}), ${EXT_FS:-unknown}, LV $(mm_gb_of "$EXT_LV_SIZE_BYTES") GB ($EXT_LV_SIZE_BYTES bytes), PV $(mm_gb_of "$EXT_PV_SIZE_BYTES") GB ($EXT_PV_SIZE_BYTES bytes), $(mm_gb_of "$EXT_FREE_BYTES") GB free by df ($EXT_FREE_BYTES bytes; diskutil info reports $EXT_FREE_INFO_BYTES bytes), location ${EXT_LOCATION:-unknown}, volume UUID ${EXT_UUID:-unknown}, mounted at $EXTERNAL_MOUNT"
  echo "Ubuntu: logical volume ${UBUNTU_LV_ID:-unknown} (UUID ${UBUNTU_LV_UUID:-unknown}) on physical volume ${UBUNTU_PV_ID:-unknown} (UUID ${UBUNTU_PV_UUID:-unknown}, index ${UBUNTU_PV_INDEX:-unknown}), LV $(mm_gb_of "$UBUNTU_LV_SIZE_BYTES") GB ($UBUNTU_LV_SIZE_BYTES bytes), PV $(mm_gb_of "$UBUNTU_PV_SIZE_BYTES") GB ($UBUNTU_PV_SIZE_BYTES bytes) — never touched"
  echo "external1TB conversion: status ${EXT_CONVERSION_STATUS:-unreadable}, progress ${EXT_CONVERSION_PROGRESS:-unknown}; LVG free space $(mm_gb_of "$EXT_LVG_FREE_BYTES") GB ($EXT_LVG_FREE_BYTES bytes)"
  echo "Ubuntu conversion: status ${UBUNTU_CONVERSION_STATUS:-unreadable}, progress ${UBUNTU_CONVERSION_PROGRESS:-unknown} — never touched"
  echo "Apple_Boot booter partitions: count $BOOTER_COUNT, sizes:${BOOTER_SIG:- none} — accounted, never written by name"
  if [ "${INST_COUNT:-0}" = 0 ]; then
    echo "Installer partition: none yet (phase B carves it from the Monterey container; no removable device is used)"
  else
    echo "Installer partition: ${INST_PART_ID:-unknown} named '${INST_PART_NAME:-unknown}' index ${INST_PART_INDEX:-unknown}, $(mm_gb_of "$INST_PART_SIZE_BYTES") GB ($INST_PART_SIZE_BYTES bytes) on $EXT_WHOLE, immediately after the Monterey APFS partition"
  fi
  if [ "$MON_COUNT" = 0 ]; then
    echo "Monterey volume: not provisioned"
  else
    echo "Monterey volume: ${MON_VOLUME_ID:-unknown} in container ${MON_CONTAINER:-unknown} (route $MON_ROUTE, count $MON_COUNT, physical store ${MON_PHYS_ID:-unknown} index ${MON_PHYS_INDEX:-unknown}), container $(mm_gb_of "$MON_CEILING_BYTES") GB ceiling, $(mm_gb_of "$MON_FREE_BYTES") GB free ($MON_FREE_BYTES bytes)"
  fi
}

mm_fingerprint() {
  FINGERPRINT="$EXT_LV_ID|$EXT_LV_UUID|$EXT_PV_ID|$EXT_PV_UUID|$EXT_UUID|$EXT_LV_SIZE_BYTES|$EXT_PV_SIZE_BYTES|$EXT_WHOLE|$UBUNTU_LV_ID|$UBUNTU_LV_UUID|$UBUNTU_PV_ID|$UBUNTU_PV_UUID|$UBUNTU_LV_SIZE_BYTES|$UBUNTU_PV_SIZE_BYTES|$BOOT_CONTAINER|$BOOT_CEILING_BYTES|$INTERNAL_WHOLE|$INTERNAL_SIG|$BOOTER_COUNT|$BOOTER_SIG|$EXT_SEQUENCE|$EXT_CONVERSION_STATUS|$EXT_LVG_FREE_BYTES"
}

mm_monterey_position_ok() {
  [ "$LAYOUT_OK" = 1 ] && [ "$MON_ROUTE" = "own-container" ] && [ "$MON_COUNT" = 1 ]
}

mm_space_gate_ab() {
  TARGET_CONTAINER=""; SPACE_ROUTE="unprovisioned"; FREE_GB=0
  if [ "$MON_COUNT" = 0 ]; then
    mm_fail "Monterey is not provisioned yet. Run phase S first: at the MontereyMigration menu choose S (space: shrink external1TB by 100 GB and create the Monterey container), then re-run this phase. The internal Catalina container shows $(mm_gb_of "$BOOT_FREE_BYTES") GB not allocated against the ${MIN_FREE_GB} GB floor, and Monterey does not share that container. Nothing was changed."
  fi
  if [ "$MON_COUNT" -gt 1 ]; then
    mm_fail "Found $MON_COUNT volumes named '$TARGET_VOLUME'. Ambiguous target — refusing to pick one. Nothing was changed."
  fi
  if [ "$MON_ROUTE" = "internal-container" ]; then
    mm_fail "A Monterey volume ($MON_VOLUME_ID) exists in the internal Catalina container $BOOT_CONTAINER. This package installs Monterey only in its own external container from phase S; refusing to reuse an internal-container volume. Nothing was changed."
  fi
  if [ "$LAYOUT_OK" != 1 ]; then
    mm_fail "Monterey is provisioned but the rig layout cannot be verified: $LAYOUT_ERROR. Order seen: ${ORDER_LINE:-unreadable}. Refusing to take target or staging decisions from an unverified layout. Nothing was changed."
  fi
  mm_monterey_position_ok || mm_fail "Monterey container $MON_CONTAINER is provisioned but not in the recorded position between the external1TB and Ubuntu physical volumes. Sequence seen: $EXT_SEQUENCE. Refusing to reuse it. Nothing was changed."
  echo "Gate boot-container: PASS (Catalina boots from internal container $BOOT_CONTAINER, physical store $BOOT_PHYS_ID on internal disk $INTERNAL_WHOLE)"
  echo "Gate layout: PASS (external sequence $EXT_SEQUENCE; Ubuntu stack and both booters accounted)"
  _ext_lv_gb=$(mm_gb_of "$EXT_LV_SIZE_BYTES")
  if [ "$_ext_lv_gb" -lt 800 ] || [ "$_ext_lv_gb" -gt 900 ]; then
    mm_fail "external1TB logical volume is ${_ext_lv_gb} GB ($EXT_LV_SIZE_BYTES bytes), outside the about 849.5 GB class expected after the phase S shrink. Refusing to proceed on an unexpected size class. Nothing was changed."
  fi
  SPACE_ROUTE="space"; TARGET_CONTAINER="$MON_CONTAINER"
  FREE_GB=$(mm_gb_of "$MON_FREE_BYTES")
  echo "Space route: Monterey volume $MON_VOLUME_ID in its own external container $MON_CONTAINER (physical store $MON_PHYS_ID on $EXT_WHOLE); floor targets that container."
  [ "$FREE_GB" -ge "$MIN_FREE_GB" ] || mm_fail "Free space ${FREE_GB} GB is below the ${MIN_FREE_GB} GB floor on the Monterey container $MON_CONTAINER ($MON_FREE_BYTES bytes free). Floor reasoning: Monterey install needs about 26 GB, the staged installer app about 12 GB, a future full (non-delta) update download about 12 GB, plus root-patch payloads, APFS snapshots, and swap on 4 GB RAM. Phase S will not shrink external1TB a second time; freeing space is an owner ruling. Nothing was changed."
  echo "Gate free-space: PASS (${FREE_GB} GB free on Monterey container $TARGET_CONTAINER, floor ${MIN_FREE_GB} GB)"
}


# Staging work-dir resolution (0.2.2 remedy). Rig evidence
# 2026-12-20 13:44 EST: the external1TB volume root is not
# writable by the rig user (root-owned Time Machine destination
# volume), so neither the 0.2.1 space marker at the root nor a
# MontereyMigrationWork folder created at the root can be
# written without sudo. Resolution order, every candidate
# probed in the dry run by creating and removing a probe file
# before ARM is offered:
#   1. existing $EXTERNAL_MOUNT/MontereyMigrationWork, writable;
#   2. $EXTERNAL_MOUNT/AcademyCatalinaUpgrade/MontereyMigrationWork
#      when that Academy folder (created by CatalinaUpgrade on
#      this rig) exists and is writable;
#   3. $EXTERNAL_MOUNT/MontereyMigrationWork created after ARM
#      when the volume root itself probes writable;
#   4. $EXTERNAL_MOUNT/MontereyMigrationWork created after ARM
#      with sudo mkdir + chown of that package folder only
#      (never the volume root, never chmod/chown of owner data),
#      gated on admin membership checked in the dry run.
# No route = dry-run STOP before ARM and, in phase S, before
# any disk surgery: shrinking the disk when staging cannot be
# written afterward would strand the migration.
mm_resolve_work_dir() {
  WORK_ROUTE=""; WORK_DIR=""; RESOLVE_ERROR=""
  _cand1="$EXTERNAL_MOUNT/MontereyMigrationWork"
  _cand2="$EXTERNAL_MOUNT/AcademyCatalinaUpgrade/MontereyMigrationWork"
  _academy="$EXTERNAL_MOUNT/AcademyCatalinaUpgrade"
  [ ! -L "$EXTERNAL_MOUNT" ] || return 1
  # Symlinked candidates are never a route: staging must be a
  # real folder on external1TB, not a redirect elsewhere. A
  # writable candidate whose contents fail the content check
  # does not strand resolution; the next route is tried, and
  # only no viable route at all is a dry-run STOP.
  if [ -d "$_cand1" ] && [ ! -L "$_cand1" ] && mm_probe_writable_dir "$_cand1"; then
    if mm_work_dir_content_check "$_cand1"; then
      WORK_DIR="$_cand1"; WORK_ROUTE="existing"; return 0
    fi
    RESOLVE_ERROR="$CONTENT_ERROR"
  fi
  if [ -d "$_academy" ] && [ ! -L "$_academy" ]; then
    if [ -d "$_cand2" ] && [ ! -L "$_cand2" ] && mm_probe_writable_dir "$_cand2"; then
      if mm_work_dir_content_check "$_cand2"; then
        WORK_DIR="$_cand2"; WORK_ROUTE="academy-subdir"; return 0
      fi
      RESOLVE_ERROR="$CONTENT_ERROR"
    fi
    if [ ! -e "$_cand2" ] && [ ! -L "$_cand2" ] && mm_probe_writable_dir "$_academy"; then
      WORK_DIR="$_cand2"; WORK_ROUTE="academy-subdir"; return 0
    fi
  fi
  if [ ! -e "$_cand1" ] && [ ! -L "$_cand1" ] && mm_probe_writable_dir "$EXTERNAL_MOUNT"; then
    WORK_DIR="$_cand1"; WORK_ROUTE="root-writable"; return 0
  fi
  if mm_is_admin && [ ! -L "$_cand1" ] && { [ ! -e "$_cand1" ] || mm_dir_empty "$_cand1"; }; then
    # Sudo-create never chowns recursively: a pre-existing
    # non-empty or unreadable MontereyMigrationWork is not a
    # route (its contents may be owner data); resolution falls
    # through to no-route STOP rather than taking ownership.
    WORK_DIR="$_cand1"; WORK_ROUTE="sudo-create"; return 0
  fi
  return 1
}
mm_work_route_line() {
  case "$WORK_ROUTE" in
    existing) echo "Gate work-dir-writable: PASS (probe file created and removed in existing staging work dir $WORK_DIR)" ;;
    academy-subdir) echo "Gate work-dir-writable: PASS (external1TB volume root is not user-writable; staging work dir $WORK_DIR is inside the existing AcademyCatalinaUpgrade folder and probed writable in this dry run)" ;;
    root-writable) echo "Gate work-dir-writable: PASS (probe file created and removed at the external1TB volume root; staging work dir $WORK_DIR will be created after ARM)" ;;
    sudo-create) echo "Gate work-dir-writable: PASS-WITH-SUDO (external1TB volume root and existing Academy folders are not user-writable; after ARM, sudo will create and chown only the package folder $WORK_DIR — never the volume root — and the admin password will be prompted; admin membership verified in this dry run)" ;;
  esac
}
# Create the resolved work dir after ARM and re-probe it. The
# only sudo write to external1TB data space in any phase is
# this package folder creation/ownership on the sudo-create
# route, disclosed in the dry run before ARM.
mm_ensure_work_dir() {
  # Revalidate at write time, before any mkdir/chown: mount,
  # parent, leaf, emptiness, and contents must still be what
  # the dry run gated. Any drift stops before a sudo write.
  [ ! -L "$EXTERNAL_MOUNT" ] || mm_fail "Staging mount $EXTERNAL_MOUNT became a symlink after the dry run. Refusing to write through it. Nothing else was changed."
  case "$WORK_DIR" in
    "$EXTERNAL_MOUNT/AcademyCatalinaUpgrade/"*)
      [ -d "$EXTERNAL_MOUNT/AcademyCatalinaUpgrade" ] && [ ! -L "$EXTERNAL_MOUNT/AcademyCatalinaUpgrade" ] || mm_fail "Academy staging parent became a symlink or vanished after the dry run. Refusing to write through it. Nothing else was changed." ;;
  esac
  [ ! -L "$WORK_DIR" ] || mm_fail "Staging work dir $WORK_DIR became a symlink after the dry run. Refusing to write through it. Nothing else was changed."
  if [ "$WORK_ROUTE" = "sudo-create" ]; then
    if [ -e "$WORK_DIR" ] && ! mm_dir_empty "$WORK_DIR"; then
      mm_fail "Staging work dir $WORK_DIR is no longer absent-or-empty at write time; refusing sudo chown of a folder whose contents were not gated. Nothing else was changed."
    fi
  else
    mm_work_dir_content_gate
  fi
  case "$WORK_ROUTE" in
    sudo-create)
      if [ -d "$WORK_DIR" ]; then
        sudo chown "$(id -un)" "$WORK_DIR" || mm_fail "Cannot take ownership of staging work dir $WORK_DIR with sudo. The folder ownership may have changed; nothing else was changed."
      else
        sudo mkdir "$WORK_DIR" || mm_fail "Cannot create staging work dir $WORK_DIR with sudo. Nothing else was changed."
        sudo chown "$(id -un)" "$WORK_DIR" || mm_fail "Cannot chown staging work dir $WORK_DIR to $(id -un). An empty root-owned folder was left there; nothing else was changed."
      fi ;;
    *)
      mkdir -p "$WORK_DIR" || mm_fail "Cannot create staging work dir $WORK_DIR. Nothing else was changed." ;;
  esac
  [ ! -L "$WORK_DIR" ] || mm_fail "Staging work dir $WORK_DIR became a symlink during creation. Refusing to write through it. Nothing else was changed."
  mm_work_dir_content_gate
  rm -f "$WORK_DIR"/.AcademyMontereyProbe.[0-9]* 2>/dev/null
  mm_probe_writable_dir "$WORK_DIR" || mm_fail "Staging work dir $WORK_DIR is still not writable after creation (probe file failed; folder mode may deny owner write). Refusing to write downloads there. Nothing else was changed."
  echo "Gate work-dir-ready: PASS ($WORK_DIR created/verified, contents revalidated, probed writable)"
}


# Work-dir content check, shared by resolution fallback, phase S
# (pre-surgery staging pre-clear), phases A/B staging plan, and
# ensure-time revalidation. Enumeration is by ls -A so dangling
# symlinks and ..-prefixed entries are seen. Sets CONTENT_ERROR
# and returns 1 on any defect; the gate wrapper STOPs with it.
mm_work_dir_content_check() { # $1 = dir to check
  CONTENT_ERROR=""
  _wd="$1"
  if [ -L "$_wd" ]; then CONTENT_ERROR="Staging work dir $_wd is a symlink. Refusing to follow symlinks in staging."; return 1; fi
  if [ -e "$_wd" ] && [ ! -d "$_wd" ]; then CONTENT_ERROR="Staging work dir path $_wd exists and is not a folder."; return 1; fi
  [ -d "$_wd" ] || return 0
  if ! mm_dir_readable "$_wd"; then CONTENT_ERROR="Staging work dir $_wd exists but cannot be listed; its contents cannot be verified as MontereyMigration artifacts only."; return 1; fi
  _names=$(ls -A "$_wd" 2>/dev/null) || { CONTENT_ERROR="Staging work dir $_wd cannot be listed."; return 1; }
  _oldifs=$IFS; IFS='
'
  for _name in $_names; do
    IFS=$_oldifs
    _entry="$_wd/$_name"
    if [ -L "$_entry" ]; then CONTENT_ERROR="Staging work dir $_wd contains symlink '$_name'. Refusing to follow symlinks in staging; move it aside or stop."; return 1; fi
    case "$_name" in
      OpenCore-Patcher.pkg|InstallAssistant.pkg|OpenCore-Patcher.pkg.part|InstallAssistant.pkg.part)
        [ -f "$_entry" ] || { CONTENT_ERROR="Staging entry '$_name' in $_wd is not a regular file."; return 1; } ;;
      .AcademyMontereyProbe.*)
        case "${_name#.AcademyMontereyProbe.}" in
          ''|*[!0-9]*) CONTENT_ERROR="Staging work dir $_wd contains '$_name', which is not a MontereyMigration artifact."; return 1 ;;
          *) [ -f "$_entry" ] || { CONTENT_ERROR="Probe leftover '$_name' in $_wd is not a regular file."; return 1; } ;;
        esac ;;
      Build-Folder)
        [ -d "$_entry" ] || { CONTENT_ERROR="Staging Build-Folder in $_wd is not a folder."; return 1; }
        mm_dir_readable "$_entry" || { CONTENT_ERROR="Staging Build-Folder in $_wd cannot be listed; its contents cannot be verified."; return 1; }
        _subnames=$(ls -A "$_entry" 2>/dev/null) || { CONTENT_ERROR="Staging Build-Folder in $_wd cannot be listed."; return 1; }
        IFS='
'
        for _subname in $_subnames; do
          IFS=$_oldifs
          if [ -L "$_entry/$_subname" ] || [ "$_subname" != "OpenCore-Build" ] || [ ! -d "$_entry/$_subname" ]; then
            CONTENT_ERROR="Staging Build-Folder contains '$_subname', which is not the OpenCore build output folder. Refusing to write into a folder that may hold owner data; move it aside or stop."; return 1
          fi
          mm_dir_readable "$_entry/$_subname" || { CONTENT_ERROR="Staging OpenCore-Build folder cannot be listed; its contents cannot be verified."; return 1; }
          _ocnames=$(ls -A "$_entry/$_subname" 2>/dev/null) || { CONTENT_ERROR="Staging OpenCore-Build folder cannot be listed."; return 1; }
          IFS='
'
          for _ocname in $_ocnames; do
            IFS=$_oldifs
            if [ -L "$_entry/$_subname/$_ocname" ]; then CONTENT_ERROR="Staging OpenCore-Build contains symlink '$_ocname'."; return 1; fi
            case "$_ocname" in
              EFI|System|boot.efi) : ;;
              *) CONTENT_ERROR="Staging OpenCore-Build contains '$_ocname', which is not OpenCore build output (EFI, System, boot.efi). Refusing to build over possible owner data; move it aside or stop."; return 1 ;;
            esac
            IFS='
'
          done
          IFS=$_oldifs
          IFS='
'
        done
        IFS=$_oldifs ;;
      .expand-InstallAssistant|.expand-OpenCore-Patcher)
        # Script-free package expansion folders (0.2.7). Phase B
        # removes and recreates each before expanding; a leftover
        # from a stopped run is package staging, never owner data
        # this package writes around. Contents are not inspected:
        # removal is by exact path with symlink refusal.
        [ -d "$_entry" ] || { CONTENT_ERROR="Staging expansion entry '$_name' in $_wd is not a folder."; return 1; } ;;
      MontereyMigration.app)
        _app_ok=1
        for _rel in Contents Contents/Resources Contents/Resources/lib \
            Contents/Resources/Phase-S-Space.command \
            Contents/Resources/Phase-A-Fetch-Verify.command \
            Contents/Resources/Phase-B-Installer-Media.command \
            Contents/Resources/Phase-E-RootPatch.command \
            Contents/Resources/Phase-D-Verify.command \
            Contents/Resources/lib/common.sh \
            Contents/Resources/lib/space.sh \
            Contents/Info.plist; do
          if [ -L "$_entry/$_rel" ] || [ ! -e "$_entry/$_rel" ]; then _app_ok=0; fi
        done
        [ "$_app_ok" = 1 ] || { CONTENT_ERROR="Staging work dir contains a MontereyMigration.app whose scripts are missing or symlinked; it is not this package's staged copy. Refusing to replace it; move it aside or stop."; return 1; }
        _app_ver=$(app_short_version "$_entry" 2>/dev/null)
        # A staged copy from an earlier 0.2.x release is this
        # package's own copy and phase B replaces it; refusing it
        # would strand every upgrade re-run. Anything outside the
        # 0.2.x lineage is not this package's staged copy.
        case "$_app_ver" in
          "$MM_VERSION"|0.2.[0-9]|0.2.[0-9][0-9]) : ;;
          *) CONTENT_ERROR="Staged MontereyMigration.app version is '${_app_ver:-unreadable}', not $MM_VERSION or an earlier 0.2.x release; it is not this package's staged copy. Refusing to replace it; move it aside or stop."; return 1 ;;
        esac ;;
      *) CONTENT_ERROR="Staging work dir $_wd already contains '$_name', which is not a MontereyMigration artifact. Refusing to write into a folder that may hold owner data; move it aside or stop."; return 1 ;;
    esac
    IFS='
'
  done
  IFS=$_oldifs
  return 0
}
mm_work_dir_content_gate() {
  mm_work_dir_content_check "$WORK_DIR" || mm_fail "$CONTENT_ERROR Nothing was changed."
}


# Staged-app targets: installer app under Applications, OCLP
# real app under Library/Application Support/Dortania (the
# Applications entry is an alias the pkg postinstall would
# create; script-free staging creates no alias and this package
# never uses or gates on the alias path). No component of
# either target may be a symlink. Checked in the dry plan and
# rechecked at write time before expansion and placement.
mm_recheck_staging_targets() {
  for _t in "$EXTERNAL_MOUNT" "$EXTERNAL_MOUNT/Applications" "$INSTALLER_APP" \
            "$EXTERNAL_MOUNT/Library" "$EXTERNAL_MOUNT/Library/Application Support" \
            "$EXTERNAL_MOUNT/Library/Application Support/Dortania" "$OCLP_APP" \
            "$EXTERNAL_MOUNT/Library/PrivilegedHelperTools"; do
    if [ -L "$_t" ]; then
      mm_fail "Staged-app target component $_t is a symlink. Refusing staged-app writes through a redirect. Nothing was changed."
    fi
  done
}

mm_staging_plan() {
  STAGING_ROUTE="external1TB"
  STAGING_MOUNT="$EXTERNAL_MOUNT"
  INSTALLER_APP="$EXTERNAL_MOUNT/Applications/Install macOS Monterey.app"
  OCLP_APP="$EXTERNAL_MOUNT/Library/Application Support/Dortania/OpenCore-Patcher.app"
  STAGING_FREE_BYTES="$EXT_FREE_BYTES"
  [ ! -L "$EXTERNAL_MOUNT" ] || mm_fail "Staging mount $EXTERNAL_MOUNT is a symlink. Refusing to stage through a redirect. Nothing was changed."
  [ -d "$EXTERNAL_MOUNT" ] || mm_fail "Staging volume $EXTERNAL_VOLUME_NAME is not mounted at $EXTERNAL_MOUNT. Downloads and both staged apps go there, never on the internal Catalina container. Nothing was changed."
  mm_resolve_work_dir || mm_fail "${RESOLVE_ERROR:+$RESOLVE_ERROR }No writable staging work-dir route on $EXTERNAL_MOUNT: the volume root is not user-writable, no writable Academy folder exists, and the current account is not an admin for the sudo-create route. Downloads cannot be staged; refusing in the dry run, before ARM. Nothing was changed."
  mm_work_route_line
  # Sudo write targets in this phase, gated in the dry run:
  # phase B expands both pinned packages script-free as the
  # current user (no admin password for expansion), may need
  # sudo to place the verified apps when destination folders
  # are not user-writable, copies OpenCore to the EFI partition
  # with sudo, and carves/erases the installer partition;
  # phase A needs sudo only on the sudo-create route.
  if [ "$1" = "B" ]; then
    mm_gate_admin "placing the staged apps if destination folders are not user-writable, the EFI copy, and installer-media creation"
  elif [ "$WORK_ROUTE" = "sudo-create" ]; then
    mm_gate_admin "creating the package staging folder"
  fi
  mm_gate_state_writable
  mm_recheck_staging_targets
  if [ -e "$EXTERNAL_MOUNT/Applications" ] && [ ! -d "$EXTERNAL_MOUNT/Applications" ]; then
    mm_fail "$EXTERNAL_MOUNT/Applications exists and is not a folder; the staged apps cannot be installed there. Nothing was changed."
  fi
  echo "Staging route: external1TB ($EXTERNAL_MOUNT, logical volume $EXT_LV_ID). Downloads, the Monterey installer app, and OpenCore-Patcher.app stage there; the internal Catalina container ($(mm_gb_of "$BOOT_FREE_BYTES") GB not allocated) and the Monterey volume receive no staging writes."
  mm_work_dir_content_gate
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
  echo "Staging plan: installer app $INSTALLER_APP (script-free pkgutil --expand-full of the pinned InstallAssistant.pkg inside $WORK_DIR, verified in staging, then placed; package scripts never run)"
  echo "Staging plan: OpenCore-Patcher.app $OCLP_APP (script-free pkgutil --expand-full of the pinned OpenCore-Patcher.pkg inside $WORK_DIR, verified in staging, then placed; package scripts never run)"
  # Phase B removes and recreates its expansion folders before
  # expanding, so a leftover expansion folder from a stopped run
  # is reclaimable staging space, credited here with its measured
  # size. Phase A does not remove them and gets no credit.
  STAGING_EXPAND_CREDIT_BYTES=0
  if [ "$1" = "B" ]; then
    for _xd in "$WORK_DIR/.expand-InstallAssistant" "$WORK_DIR/.expand-OpenCore-Patcher"; do
      if [ -d "$_xd" ] && [ ! -L "$_xd" ]; then
        _xkb=$(du -sk "$_xd" 2>/dev/null | awk '{print $1}')
        case "$_xkb" in ''|*[!0-9]*) _xkb=0 ;; esac
        STAGING_EXPAND_CREDIT_BYTES=$(( STAGING_EXPAND_CREDIT_BYTES + _xkb * 1024 ))
      fi
    done
  fi
  STAGING_EFFECTIVE_FREE_BYTES=$(( STAGING_FREE_BYTES + STAGING_EXPAND_CREDIT_BYTES ))
  echo "Staging budget: downloads still missing $STAGING_MISSING_DOWNLOAD_BYTES bytes + installer app $STAGE_INSTALLER_APP_BYTES bytes + OpenCore-Patcher.app $STAGE_OCLP_APP_BYTES bytes + margin $STAGE_MARGIN_BYTES bytes = $STAGING_REQUIRED_BYTES bytes required on $STAGING_ROUTE; free there is $STAGING_FREE_BYTES bytes ($(mm_gb_of "$STAGING_FREE_BYTES") GB), plus $STAGING_EXPAND_CREDIT_BYTES bytes reclaimable from prior expansion folders phase B removes and recreates, effective $STAGING_EFFECTIVE_FREE_BYTES bytes."
  [ "$STAGING_EFFECTIVE_FREE_BYTES" -ge "$STAGING_REQUIRED_BYTES" ] || mm_fail "Staging space insufficient on $STAGING_ROUTE ($STAGING_MOUNT): $STAGING_FREE_BYTES bytes free plus $STAGING_EXPAND_CREDIT_BYTES reclaimable expansion bytes = $STAGING_EFFECTIVE_FREE_BYTES effective, $STAGING_REQUIRED_BYTES bytes required (downloads still missing $STAGING_MISSING_DOWNLOAD_BYTES + installer app $STAGE_INSTALLER_APP_BYTES + OpenCore-Patcher.app $STAGE_OCLP_APP_BYTES + margin $STAGE_MARGIN_BYTES). Refusing to start staging writes a volume cannot hold; staging never falls back to the internal Catalina container or the Monterey volume. Free space on external1TB or stop; this package never deletes user data to make room. Nothing was changed."
  echo "Gate staging-space: PASS ($STAGING_EFFECTIVE_FREE_BYTES effective bytes free on $STAGING_ROUTE including $STAGING_EXPAND_CREDIT_BYTES reclaimable expansion bytes, $STAGING_REQUIRED_BYTES bytes required)"
}
