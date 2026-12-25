# common.sh — shared gates for MontereyMigration phases S/A/B/E/D (0.2.7).
# Bash 3.2 compatible (stock macOS). Sourced, never executed directly.
# Test hooks (off-machine gate tests only): MONTEREY_TEST_MODEL,
# MONTEREY_TEST_OS_VERSION, MONTEREY_TEST_OS_BUILD,
# MONTEREY_TEST_RAM_GB, MONTEREY_TEST_AC (yes/no),
# MONTEREY_TEST_CONTAINER, MONTEREY_TEST_BOOT_WHOLE,
# MONTEREY_TEST_DISPLAY, MONTEREY_TEST_WIFI, MONTEREY_TEST_BLUETOOTH,
# MONTEREY_TEST_AUDIO, MONTEREY_TEST_CSR, MONTEREY_TEST_OCLP_SYS_APP,
# MONTEREY_TEST_HELPER, and the path redirects
# MONTEREY_STATE_DIR, MONTEREY_WORK_DIR, MONTEREY_INSTALLER_APP,
# MONTEREY_OCLP_APP, MONTEREY_JAVADISTRO_APP, MONTEREY_VOLUMES_DIR,
# MONTEREY_TARGET_MOUNT, MONTEREY_EXTERNAL_MOUNT,
# MONTEREY_TEST_ADMIN (yes/no), MONTEREY_TEST_UNWRITABLE (colon-
# separated path suffixes the writability probe must treat as
# permission-denied, simulating rig volume-root ownership in
# off-machine tests that run as root), MONTEREY_TEST_UNREADABLE
# (same, for directory listing). Every one of those
# is INERT unless the test-mode marker file
# ~/.academy-monterey-migration-test-mode exists: environment alone
# cannot trigger them on the rig, and the marker must never be
# created there (see README). No removable-media device is an
# input to any phase: installer media is a partition on the
# external 1 TB disk already in play (phase B, 0.2.6 media
# partition; 0.2.7 script-free package staging).
# Space-phase layout inventory and
# the staging plan live in lib/space.sh (diskutil seam). Pins below
# have NO override: a mismatch is a STOP, never a search for
# alternatives.
MM_TEST_MODE=0
if [ -n "${HOME:-}" ] && [ -f "$HOME/.academy-monterey-migration-test-mode" ]; then
  MM_TEST_MODE=1
fi
if [ "$MM_TEST_MODE" != 1 ]; then
  unset MONTEREY_TEST_MODEL MONTEREY_TEST_OS_VERSION \
    MONTEREY_TEST_OS_BUILD MONTEREY_TEST_RAM_GB MONTEREY_TEST_AC \
    MONTEREY_TEST_CONTAINER MONTEREY_TEST_BOOT_WHOLE \
    MONTEREY_TEST_DISPLAY MONTEREY_TEST_WIFI MONTEREY_TEST_BLUETOOTH \
    MONTEREY_TEST_AUDIO MONTEREY_TEST_CSR MONTEREY_TEST_OCLP_SYS_APP \
    MONTEREY_TEST_HELPER MONTEREY_STATE_DIR \
    MONTEREY_WORK_DIR MONTEREY_INSTALLER_APP MONTEREY_OCLP_APP \
    MONTEREY_JAVADISTRO_APP MONTEREY_VOLUMES_DIR \
    MONTEREY_TARGET_MOUNT MONTEREY_EXTERNAL_MOUNT \
    MONTEREY_TEST_ADMIN MONTEREY_TEST_UNWRITABLE \
    MONTEREY_TEST_UNREADABLE
fi

MM_VERSION="0.2.7"
EXPECTED_MODEL="MacBookAir5,2"
TARGET_OS="12.7.6"
TARGET_BUILD="21H1320"
TARGET_VOLUME="Monterey"
MIN_FREE_GB=60
# Installer media (0.2.6): a dedicated JHFS+ partition on the
# external 1 TB disk, carved by shrinking the Monterey APFS
# container from its 100 GB class to 80 GB. createinstallmedia
# rejects APFS volumes ("APFS disks may not be used as bootable
# install media"), so the media partition is JHFS+, never an
# APFS volume inside the target container. No removable device
# is required or accepted as an input.
INSTALLER_PART_NAME="MontereyInstaller"
INSTALLER_MEDIA_NAME="Install macOS Monterey"
INSTALLER_PART_GB=20
BACKUP_MAX_AGE_DAYS=7

OCLP_VERSION="2.5.1"
OCLP_URL="https://github.com/dortania/OpenCore-Legacy-Patcher/releases/download/2.5.1/OpenCore-Patcher.pkg"
OCLP_SIZE=738123145
OCLP_SHA256="e4b65f633f97818b26135ba19e528e59dd100a986cf11bdcde62ef51f1e1603a"
OCLP_SIGNER="Developer ID Installer: Mykola Grymalyuk (S74BDJXQMD)"

INSTALLER_URL="https://swcdn.apple.com/content/downloads/24/16/062-40406-A_LQ4WW26M04/j7bl9ygay5prezturwh72ai10fvseh2uhw/InstallAssistant.pkg"
INSTALLER_SIZE=12409187001
INSTALLER_SHA1="c6c739887291bb4ac38f62e98a783ea078c7a529"
# Bundle version (CFBundleShortVersionString) of the Install macOS
# Monterey.app that the pinned InstallAssistant.pkg installs: Apple
# versions the installer app in the 17.x series, and 17.7.61 is the
# app for Monterey 12.7.6 build 21H1320. Phase B gates on it exactly.
INSTALLER_APP_VERSION="17.7.61"

# Staging budget, bytes. Phase A downloads both pinned artifacts;
# phase B expands them into the Monterey installer app (about 12 GB,
# budgeted 13 GB) and OpenCore-Patcher.app (budgeted 1.5 GB). The
# staging gate reserves downloads still missing plus both app
# expansions plus a 5 GB margin on the actual staging filesystem
# before ARM, so no phase starts writing about 25 GB onto a volume
# that cannot hold it. The staging filesystem is external1TB, never
# the internal Catalina container (about 12.7 GB not allocated on
# the rig) and never the Monterey volume. See mm_staging_plan in
# lib/space.sh.
STAGE_DOWNLOAD_BYTES=$(( OCLP_SIZE + INSTALLER_SIZE ))
STAGE_INSTALLER_APP_BYTES=13000000000
STAGE_OCLP_APP_BYTES=1500000000
STAGE_MARGIN_BYTES=5000000000

STATE_DIR="${MONTEREY_STATE_DIR:-$HOME/Library/Logs/AcademyMontereyMigration}"
STATE="$STATE_DIR/state.txt"
WORK_DIR="${MONTEREY_WORK_DIR:-$HOME/MontereyMigrationWork}"
INSTALLER_APP="${MONTEREY_INSTALLER_APP:-/Applications/Install macOS Monterey.app}"
OCLP_APP="${MONTEREY_OCLP_APP:-/Applications/OpenCore-Patcher.app}"
TARGET_MOUNT="${MONTEREY_TARGET_MOUNT:-/Volumes/Monterey}"
VOLUMES_DIR="${MONTEREY_VOLUMES_DIR:-/Volumes}"

mm_init() { # $1 = phase letter
  PHASE_LETTER="$1"
  if [ -L "$STATE_DIR" ] || [ -L "$STATE_DIR/state.txt" ] || [ -L "$STATE_DIR/phase-$1.log" ]; then
    echo "STOP: state path under $STATE_DIR is a symlink. Refusing to write logs/state through a redirect."
    exit 1
  fi
  mkdir -p "$STATE_DIR" || { echo "STOP: cannot create state dir $STATE_DIR"; exit 1; }
  LOG="$STATE_DIR/phase-$1.log"
  exec > >(tee -a "$LOG") 2>&1
  echo "=== MontereyMigration $MM_VERSION phase $1 — MacBookAir5,2 to macOS Monterey $TARGET_OS (build $TARGET_BUILD) ==="
  echo "Date: $(date)  Log: $LOG  State: $STATE"
  echo "PERMANENT FLAGS: Monterey is unsupported by Apple on this model; SIP stays lowered on the Monterey volume; root patches are wiped by macOS updates and must be reapplied; no delta updates; Monterey security updates ended 2024-07-29."
}

# Writability probe (0.2.2 remedy): every path any phase writes
# is probed in that phase's dry run, before ARM is offered, by
# creating and removing a probe file in the exact directory.
# The 0.2.1 defect was a knowable constraint surfacing after
# ARM+OVERRIDE: the space marker at the external1TB volume root
# was permission-denied on the rig (root-owned Time Machine
# destination volume). [ -w ] alone is not evidence; only a
# created-and-removed probe file is.
mm_probe_writable_dir() { # $1 dir; returns 0 iff probe file created+removed
  [ -d "$1" ] || return 1
  if [ -n "${MONTEREY_TEST_UNWRITABLE:-}" ]; then
    _oldifs=$IFS; IFS=:
    for _suf in $MONTEREY_TEST_UNWRITABLE; do
      IFS=$_oldifs
      case "$1" in *"$_suf") return 1 ;; esac
      IFS=:
    done
    IFS=$_oldifs
  fi
  _probe="$1/.AcademyMontereyProbe.$$"
  # noclobber: a pre-existing probe path (including a symlink
  # planted to redirect the write) fails the probe instead of
  # being followed or truncated.
  ( set -C; printf 'probe\n' > "$_probe" ) 2>/dev/null || return 1
  rm -f "$_probe" 2>/dev/null
  [ ! -e "$_probe" ]
}
# Admin membership, checked in dry run wherever a phase's writes
# need sudo (installer apps, EFI copy, installer partition,
# root patch, or
# creating the package staging dir on a root-owned volume root).
# A non-admin account is a dry-run STOP, never an after-ARM
# surprise at a password prompt that cannot succeed.
mm_is_admin() {
  if [ -n "${MONTEREY_TEST_ADMIN:-}" ]; then
    [ "$MONTEREY_TEST_ADMIN" = "yes" ]; return
  fi
  case " $(id -Gn 2>/dev/null) " in *" admin "*) return 0 ;; *) return 1 ;; esac
}
mm_gate_admin() { # $1 = what needs sudo
  if mm_is_admin; then
    echo "Gate admin: PASS (current account is in the admin group; $1 will prompt for the admin password after ARM)"
  else
    mm_fail "Current account is not in the admin group, and $1 requires sudo. Log in as an admin account and re-run. Nothing was changed."
  fi
}
# State/log dir probe: mm_init already writes the phase log
# there; this gate line makes writability explicit in the dry
# run before ARM, for every phase.
mm_gate_state_writable() {
  if mm_probe_writable_dir "$STATE_DIR"; then
    echo "Gate state-writable: PASS (probe file created and removed in $STATE_DIR; logs, state, and the space-phase marker live there)"
  else
    mm_fail "State dir $STATE_DIR is not writable (probe file could not be created and removed). Logs, state, and the resume marker cannot be recorded; refusing before ARM. Nothing was changed."
  fi
}


# Directory emptiness with unreadable distinguished from empty:
# ls on an unreadable directory fails, and treating that as
# empty would route sudo chown onto a folder whose contents
# were never inspected. Returns 0 only when listing succeeds
# and shows no entries.
mm_dir_empty() { # $1 dir
  [ -d "$1" ] || return 1
  if [ -n "${MONTEREY_TEST_UNREADABLE:-}" ]; then
    _oldifs=$IFS; IFS=:
    for _suf in $MONTEREY_TEST_UNREADABLE; do
      IFS=$_oldifs
      case "$1" in *"$_suf") return 1 ;; esac
      IFS=:
    done
    IFS=$_oldifs
  fi
  _entries=$(ls -A "$1" 2>/dev/null) || return 1
  [ -z "$_entries" ]
}
mm_dir_readable() { # $1 dir
  [ -d "$1" ] && [ -r "$1" ] || return 1
  if [ -n "${MONTEREY_TEST_UNREADABLE:-}" ]; then
    _oldifs=$IFS; IFS=:
    for _suf in $MONTEREY_TEST_UNREADABLE; do
      IFS=$_oldifs
      case "$1" in *"$_suf") return 1 ;; esac
      IFS=:
    done
    IFS=$_oldifs
  fi
  ls -A "$1" >/dev/null 2>&1
}

mm_fail() { echo "STOP: $1"; echo "state=STOPPED version=$MM_VERSION reason=$1" >> "$STATE"; exit 1; }
mm_state() { echo "state=$1 version=$MM_VERSION" >> "$STATE"; echo "State recorded: $1"; }

info_field() { # $1 text, $2 key
  printf '%s\n' "$1" | awk -F: -v k="$2" '
    { key = $1; gsub(/^ +| +$/, "", key)
      if (key == k) { sub(/^[^:]*: */, ""); print; exit } }'
}

app_short_version() { # $1 app bundle; prints CFBundleShortVersionString or nothing
  defaults read "$1/Contents/Info" CFBundleShortVersionString 2>/dev/null
}

inv_model() {
  if [ -n "${MONTEREY_TEST_MODEL:-}" ]; then echo "$MONTEREY_TEST_MODEL";
  else sysctl -n hw.model 2>/dev/null || echo unknown; fi
}
inv_os() {
  if [ -n "${MONTEREY_TEST_OS_VERSION:-}" ]; then echo "$MONTEREY_TEST_OS_VERSION";
  else sw_vers -productVersion 2>/dev/null || echo unknown; fi
}
inv_build() {
  if [ -n "${MONTEREY_TEST_OS_BUILD:-}" ]; then echo "$MONTEREY_TEST_OS_BUILD";
  else sw_vers -buildVersion 2>/dev/null || echo unknown; fi
}
inv_ram_gb() {
  if [ -n "${MONTEREY_TEST_RAM_GB:-}" ]; then echo "$MONTEREY_TEST_RAM_GB";
  else
    _b=$(sysctl -n hw.memsize 2>/dev/null || echo 0)
    case "$_b" in ''|*[!0-9]*) _b=0 ;; esac
    echo $(( _b / 1073741824 ))
  fi
}
inv_ac() { # prints yes/no
  if [ -n "${MONTEREY_TEST_AC:-}" ]; then echo "$MONTEREY_TEST_AC";
  elif pmset -g batt 2>/dev/null | grep -q "AC Power"; then echo yes; else echo no; fi
}
# Time Machine inventory, read live from tmutil on this Catalina
# system: destinationinfo (name, mount point, ID per destination)
# and latestbackup. Sets TM_DEST_COUNT, TM_DEST_LINE (one
# "name at mount (ID ...)" per destination, semicolon-joined),
# TM_LATEST (path or empty), BACKUP_AGE (whole days or "none"),
# TM_ON_SURGERY_DISK (1 when any destination name or mount is
# external1TB or Ubuntu — both live on the external physical
# disk phase S repartitions), and BACKUP_OK (1 only when a
# destination exists off that disk, a latest backup is visible
# to this system, and it is within the age limit). A backup on
# the surgery disk itself never passes the gate, however recent:
# it shares the disk being resized. Nothing here claims a
# visible backup covers this Catalina system; a destination can
# hold backups of other systems, and a backup made under
# another system may not be visible here at all.
mm_days_from_civil() { # $1 YYYY-MM-DD -> days since 1970-01-01
  printf '%s' "$1" | awk -F- '{
    y = $1; m = $2; d = $3
    if (m <= 2) { y -= 1; m += 12 }
    era = int(y / 400)
    yoe = y - era * 400
    doy = int((153 * (m - 3) + 2) / 5) + d - 1
    doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    print era * 146097 + doe - 719468 }'
}
mm_backup_inventory() {
  TM_DEST_COUNT=0; TM_DEST_LINE=""; TM_LATEST=""; TM_ON_SURGERY_DISK=0
  BACKUP_AGE="none"; BACKUP_OK=0
  _dest=$(tmutil destinationinfo 2>/dev/null) || _dest=""
  if [ -n "$_dest" ]; then
    _parsed=$(printf '%s\n' "$_dest" | awk '
      function flush() {
        if (name != "") print name "|" mount "|" id
        name = ""; mount = ""; id = "" }
      /^=+[[:space:]]*$/ { flush(); next }
      /^Name[[:space:]]*:/ { sub(/^[^:]*:[[:space:]]*/, ""); name = $0; next }
      /^Mount Point[[:space:]]*:/ { sub(/^[^:]*:[[:space:]]*/, ""); mount = $0; next }
      /^ID[[:space:]]*:/ { sub(/^[^:]*:[[:space:]]*/, ""); id = $0; next }
      END { flush() }')
    while IFS='|' read -r _n _m _id; do
      [ -n "$_n" ] || continue
      TM_DEST_COUNT=$(( TM_DEST_COUNT + 1 ))
      [ -n "$TM_DEST_LINE" ] && TM_DEST_LINE="$TM_DEST_LINE; "
      TM_DEST_LINE="${TM_DEST_LINE}${_n} at ${_m:-unknown mount} (ID ${_id:-unknown})"
      # Surgery-disk detection: external1TB and Ubuntu are the
      # two CoreStorage stacks on the external physical disk
      # phase S shrinks/repartitions. A destination named for or
      # mounted at either shares that disk.
      case "$_n" in external1TB|Ubuntu) TM_ON_SURGERY_DISK=1 ;; esac
      case "$_m" in
        /Volumes/external1TB|/Volumes/external1TB/*|*/external1TB|\
        /Volumes/Ubuntu|/Volumes/Ubuntu/*|*/Ubuntu)
          TM_ON_SURGERY_DISK=1 ;;
      esac
    done <<MMEOF
$_parsed
MMEOF
  fi
  TM_LATEST=$(tmutil latestbackup 2>/dev/null) || TM_LATEST=""
  TM_LATEST=$(printf '%s' "$TM_LATEST" | awk 'NF { print; exit }')
  if [ -n "$TM_LATEST" ]; then
    _d=$(printf '%s' "$TM_LATEST" | grep -o '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' | tail -1)
    if [ -n "$_d" ]; then
      _then=$(mm_days_from_civil "$_d")
      _today=$(mm_days_from_civil "$(date +%Y-%m-%d)")
      case "$_then" in ''|*[!0-9-]*) : ;; *)
        case "$_today" in ''|*[!0-9-]*) : ;; *)
          BACKUP_AGE=$(( _today - _then ))
          [ "$BACKUP_AGE" -lt 0 ] && BACKUP_AGE=0 ;;
        esac ;;
      esac
    fi
  fi
  case "$TM_LATEST" in
    */external1TB/*|*/Ubuntu/*) TM_ON_SURGERY_DISK=1 ;;
  esac
  if [ "$TM_DEST_COUNT" -ge 1 ] && [ "$TM_ON_SURGERY_DISK" != 1 ] && \
     [ "$BACKUP_AGE" != "none" ] && \
     [ "$BACKUP_AGE" -le "$BACKUP_MAX_AGE_DAYS" ]; then
    BACKUP_OK=1
  fi
}
inv_container() {
  if [ -n "${MONTEREY_TEST_CONTAINER:-}" ]; then echo "$MONTEREY_TEST_CONTAINER"; return; fi
  _info=$(diskutil info / 2>/dev/null) || { echo ""; return; }
  info_field "$_info" "APFS Container"
}
inv_boot_whole() {
  if [ -n "${MONTEREY_TEST_BOOT_WHOLE:-}" ]; then echo "$MONTEREY_TEST_BOOT_WHOLE"; return; fi
  _info=$(diskutil info / 2>/dev/null) || { echo ""; return; }
  info_field "$_info" "Part of Whole"
}

# Basic gates shared by phases S, A, and B: exact model, Catalina
# 10.15.x start, AC, RAM report (warn under 8 GB; this rig has 4 GB
# — never a hard stop). Sets MODEL OS_VER RAM_GB CONTAINER
# BOOT_WHOLE. CONTAINER is the internal Catalina boot container
# from diskutil info /; BOOT_WHOLE is its synthesized container
# disk, not a physical disk. Physical-disk identity comes from
# the layout inventory in lib/space.sh.
mm_gates_basic() {
  MODEL=$(inv_model); OS_VER=$(inv_os); RAM_GB=$(inv_ram_gb)
  CONTAINER=$(inv_container); BOOT_WHOLE=$(inv_boot_whole)
  BACKUP_AGE="none"; BACKUP_OK=0; TM_DEST_COUNT=0; TM_DEST_LINE=""; TM_LATEST=""; TM_ON_SURGERY_DISK=0
  echo "Model: $MODEL | RAM: ${RAM_GB} GB | Current OS: $OS_VER (build $(inv_build))"
  [ "$MODEL" = "$EXPECTED_MODEL" ] || mm_fail "Model is $MODEL; this package is built only for $EXPECTED_MODEL (MacBook Air 13-inch, Mid 2012). Nothing was changed."
  echo "Gate model: PASS"
  case "$OS_VER" in
    10.15.*) echo "Gate starting-OS: PASS (Catalina $OS_VER)" ;;
    *) mm_fail "Expected starting OS Catalina 10.15.x for phases S/A/B, found $OS_VER. Nothing was changed." ;;
  esac
  if [ "$RAM_GB" -lt 8 ]; then
    echo "Gate RAM: WARN — ${RAM_GB} GB is under 8 GB. This rig has 4 GB by design; Monterey on 4 GB is slow, swap-heavy, and single-app work. Proceeding is the owner's ruled choice, not a defect."
  else
    echo "Gate RAM: PASS (${RAM_GB} GB)"
  fi
  [ "$(inv_ac)" = "yes" ] || mm_fail "Not on AC power. Connect the power adapter and re-run. Nothing was changed."
  echo "Gate AC: PASS"
  [ -n "$CONTAINER" ] || mm_fail "Cannot identify the APFS container of the Catalina boot volume. Refusing to guess. Nothing was changed."
  [ -n "$BOOT_WHOLE" ] || mm_fail "Cannot identify the boot disk. Refusing to guess which disk is internal. Nothing was changed."
}

# Backup gate line. Reads tmutil live and reports the actual
# destination name and mount plus the latest backup visible to
# this Catalina system and its age, or that none is visible. A
# destination on external1TB or Ubuntu — the external physical
# disk phase S repartitions — warns and requires OVERRIDE
# however recent the backup: it shares the surgery disk. A
# visible backup is never claimed to cover this Catalina system,
# and none visible does not prove none exists elsewhere.
mm_gate_backup() {
  mm_backup_inventory
  if [ "$TM_ON_SURGERY_DISK" = 1 ]; then
    echo "Gate backup: WARN — Time Machine destination visible to this Catalina system: $TM_DEST_LINE. Latest backup visible to this system: ${TM_LATEST:-none} (age: ${BACKUP_AGE}). That destination is on external1TB/Ubuntu, the external physical disk phase S shrinks and repartitions: the backup shares the disk being resized and does not protect against surgery-disk failure, however recent it is. Coverage of this Catalina system is not claimed. ARM will require a typed OVERRIDE."
  elif [ "$TM_DEST_COUNT" = 0 ]; then
    echo "Gate backup: WARN — tmutil destinationinfo on this Catalina system shows no Time Machine destination, and latestbackup shows ${TM_LATEST:-none}. That does not prove no backup exists on another volume or system, and no backup is claimed to cover this Catalina system. ARM will require a typed OVERRIDE."
  elif [ "$BACKUP_AGE" = "none" ]; then
    echo "Gate backup: WARN — Time Machine destination visible to this Catalina system: $TM_DEST_LINE. tmutil latestbackup shows no backup visible to this system. That does not prove no backup exists elsewhere, and no earlier backup is claimed to cover this Catalina system. ARM will require a typed OVERRIDE."
  elif [ "$BACKUP_OK" != 1 ]; then
    echo "Gate backup: WARN — Time Machine destination visible to this Catalina system: $TM_DEST_LINE. Latest backup visible to this system: $TM_LATEST (${BACKUP_AGE} days old, limit ${BACKUP_MAX_AGE_DAYS}). It is not claimed to cover this Catalina system. ARM will require a typed OVERRIDE."
  else
    echo "Gate backup: PASS (destination $TM_DEST_LINE; latest backup visible to this system $TM_LATEST, ${BACKUP_AGE} days old; coverage of this Catalina system is not claimed)"
  fi
}

# Gates for phases A and B: basic gates, layout inventory, then
# the space gate (plain run-phase-S-first STOP before Monterey is
# provisioned; full layout verification, Monterey-container floor,
# and external1TB staging plan after it), then the backup gate.
mm_gates_ab() {
  mm_gates_basic
  mm_layout_inventory
  mm_layout_print
  mm_space_gate_ab
  echo "Internal Catalina container: $BOOT_CONTAINER | Monterey target container: $TARGET_CONTAINER | boot container disk: $BOOT_WHOLE"
  mm_staging_plan "$PHASE_LETTER"
  mm_gate_backup
}

# Typed ARM, then backup OVERRIDE if the backup gate warned.
# Returns 0 when armed, 1 when the operator declined (clean exit).
mm_arm() { # $1 = one-line plan summary
  echo "DRY RUN complete. No partition, volume, download, or install changes were made; dry-run writes are only the phase log/state lines and probe files created and removed in the directories named above."
  echo "Plan: $1"
  printf "Type ARM to proceed, anything else to stop: "
  # IFS= keeps leading/trailing whitespace, so a whitespace-padded
  # " ARM" or "ARM " is not ARM. The typed word must match exactly.
  IFS= read -r _ans || _ans=""
  if [ "$_ans" != "ARM" ]; then echo "Not armed. Exiting clean. Nothing was changed."; return 1; fi
  if [ "${BACKUP_OK:-0}" != 1 ]; then
    _tm_same=""
    [ "${TM_ON_SURGERY_DISK:-0}" = 1 ] && _tm_same=" The destination is on the external surgery disk (external1TB/Ubuntu) itself."
    printf "Backup gate did not pass (destination visible to this system: %s; latest visible: %s; age: %s; none visible does not prove none exists, and no backup is claimed to cover this Catalina system).%s Type OVERRIDE to proceed without a recent off-surgery-disk backup visible to this system: " "${TM_DEST_LINE:-none}" "${TM_LATEST:-none}" "${BACKUP_AGE:-none}" "$_tm_same"
    IFS= read -r _ov || _ov=""
    [ "$_ov" = "OVERRIDE" ] || mm_fail "Backup gate did not pass and no OVERRIDE was typed. Nothing was changed."
    echo "Backup OVERRIDE accepted and logged."
  fi
  return 0
}

file_size() { wc -c < "$1" 2>/dev/null | tr -d ' '; }

# Verify one pinned artifact: exact size, then exact hash.
# $1 path, $2 expected size, $3 hash algorithm (256 or 1), $4 expected hash, $5 label
mm_verify_pin() {
  [ -f "$1" ] || mm_fail "$5 is missing at $1. Run phase A first. Nothing was changed."
  _sz=$(file_size "$1")
  [ "$_sz" = "$2" ] || mm_fail "$5 size is ${_sz:-unknown} bytes, pinned $2 bytes. STOP — refusing a mismatched artifact; no alternative will be searched for."
  _h=$(shasum -a "$3" "$1" 2>/dev/null | awk '{print $1}')
  [ "$_h" = "$4" ] || mm_fail "$5 SHA-$3 is ${_h:-unknown}, pinned $4. STOP — refusing a mismatched artifact; no alternative will be searched for."
  echo "Gate pin: PASS ($5, $2 bytes, SHA-$3 matches PIN.md)"
}

# OCLP signature gate: the signer is third-party reported, so this
# runtime check on the rig is the authority. STOP on any mismatch.
mm_verify_oclp_signature() { # $1 pkg path
  _sig=$(pkgutil --check-signature "$1" 2>&1) || mm_fail "pkgutil --check-signature failed for OpenCore-Patcher.pkg. Output: $_sig STOP — signature unverifiable, refusing to use it."
  printf '%s\n' "$_sig"
  printf '%s' "$_sig" | grep -qF "$OCLP_SIGNER" || mm_fail "OpenCore-Patcher.pkg signer does not match the pinned '$OCLP_SIGNER'. STOP — refusing to use it; no alternative will be searched for."
  # Catalina pkgutil prints no notarization line (rig evidence
  # 2026-12-24); notarization is read from spctl, which on the rig
  # returned "accepted / source=Notarized Developer ID".
  _spctl=$(spctl --assess --type install -v "$1" 2>&1) || mm_fail "spctl assessment failed for OpenCore-Patcher.pkg. Output: $_spctl STOP — notarization unverifiable, refusing to use it."
  printf '%s\n' "$_spctl"
  printf '%s' "$_spctl" | grep -q "accepted" || mm_fail "OpenCore-Patcher.pkg spctl assessment does not state accepted. Output: $_spctl STOP — refusing to use it."
  printf '%s' "$_spctl" | grep -qF "Notarized Developer ID" || mm_fail "OpenCore-Patcher.pkg spctl assessment does not state Notarized Developer ID. Output: $_spctl STOP — refusing to use it."
  echo "Gate OCLP-signature: PASS (signer matches PIN.md; spctl accepted, Notarized Developer ID)"
}

# Apple installer package signature gate.
mm_verify_installer_signature() { # $1 pkg path
  _sig=$(pkgutil --check-signature "$1" 2>&1) || mm_fail "pkgutil --check-signature failed for InstallAssistant.pkg. Output: $_sig STOP — signature unverifiable, refusing to use it."
  printf '%s\n' "$_sig"
  printf '%s' "$_sig" | grep -qi "Apple" || mm_fail "InstallAssistant.pkg signature output names no Apple signer. STOP — refusing to use it."
  echo "Gate installer-signature: PASS (Apple signer present)"
}


# --- Script-free package staging (0.2.7 remedy) ---
# Rig evidence 2026-12-25: phase B 0.2.6 gates passed, then
# installing the pinned InstallAssistant.pkg onto the external
# HFS+ staging volume with the package installer failed running
# the package scripts ("An error occurred while running scripts
# from the package InstallAssistant.pkg"). No volume or media
# change was made. Staging both pinned packages through their
# install scripts onto a non-boot volume was the design defect.
# Phase B now expands each pinned package payload with
# pkgutil --expand-full into a staging folder inside the work
# dir on external1TB. Expansion runs no package scripts and
# needs no admin password. The app bundle is located in the
# expanded payload by exact bundle name (exactly one match or
# STOP), verified in staging, and only then placed at its
# destination: a pre-existing destination app is moved aside to
# a dated .previous- name (never merged, never deleted), the
# staged app is renamed into place (ditto only if rename cannot
# cross filesystems), and destination identity is verified
# again. Any failure STOPs with the prior app restored or left
# intact, before any EFI, carve, or media change. Placement may
# prompt for the admin password when the destination folder on
# external1TB is not user-writable; expansion never does.
# codesign/spctl decision: codesign verification is fatal on
# any failure for both apps. spctl --assess --type execute is
# fatal on explicit rejection and non-fatal only when the spctl
# tool itself is absent.
SHAREDSUPPORT_MIN_BYTES=8000000000

mm_app_total_bytes() { # $1 app; prints allocated bytes (du) or nothing
  _kb=$(du -sk "$1" 2>/dev/null | awk '{print $1}')
  case "$_kb" in ''|*[!0-9]*) return 1 ;; esac
  echo $(( _kb * 1024 ))
}

mm_spctl_execute_gate() { # $1 app, $2 label; 0 pass, 1 reject (MM_VERIFY_ERROR set)
  if ! command -v spctl >/dev/null 2>&1; then
    echo "Gate spctl-execute: SKIP ($2; spctl tool absent on this system, codesign gate already applied)"
    return 0
  fi
  _sp=$(spctl --assess --type execute -v "$1" 2>&1)
  if [ $? -ne 0 ] || ! printf '%s' "$_sp" | grep -q "accepted"; then
    MM_VERIFY_ERROR="$2 spctl --assess --type execute rejected $1. Output: $_sp"
    return 1
  fi
  echo "Gate spctl-execute: PASS ($2 accepted: $_sp)"
  return 0
}

# Verify the Monterey installer app bundle at $1 ($2 = staged or
# destination). Returns 1 with MM_VERIFY_ERROR on any defect;
# the caller decides STOP wording and restore. Identity: exact
# bundle name, CFBundleShortVersionString exactly
# $INSTALLER_APP_VERSION (Apple versions the installer app in
# the 17.x series; 17.7.61 is the app for Monterey $TARGET_OS
# build $TARGET_BUILD; an exact $TARGET_OS string is also
# accepted, as before), createinstallmedia present and
# executable, Contents/SharedSupport/SharedSupport.dmg present
# at or above $SHAREDSUPPORT_MIN_BYTES logical bytes, total
# allocated size within the $STAGE_INSTALLER_APP_BYTES staging
# budget, codesign against the Apple anchor, spctl execute.
mm_verify_installer_app() { # $1 app, $2 where
  MM_VERIFY_ERROR=""
  [ -d "$1" ] && [ ! -L "$1" ] || { MM_VERIFY_ERROR="Installer app ($2) is not a real folder at $1."; return 1; }
  case "$1" in
    *"/Install macOS Monterey.app") : ;;
    *) MM_VERIFY_ERROR="Installer app path ($2) '$1' is not 'Install macOS Monterey.app'. Refusing any other installer."; return 1 ;;
  esac
  INSTALLER_APP_VER=$(app_short_version "$1")
  case "$INSTALLER_APP_VER" in
    "$INSTALLER_APP_VERSION"|"$TARGET_OS") : ;;
    *) MM_VERIFY_ERROR="Installer app version ($2) is '${INSTALLER_APP_VER:-unreadable}', not the pinned Monterey $TARGET_OS (build $TARGET_BUILD) installer app version $INSTALLER_APP_VERSION. Refusing to build media from an unpinned installer."; return 1 ;;
  esac
  CREATEINSTALLMEDIA="$1/Contents/Resources/createinstallmedia"
  [ -f "$CREATEINSTALLMEDIA" ] && [ ! -L "$CREATEINSTALLMEDIA" ] && [ -x "$CREATEINSTALLMEDIA" ] || { MM_VERIFY_ERROR="createinstallmedia is missing, symlinked, or not executable inside installer app ($2) $1."; return 1; }
  _ss="$1/Contents/SharedSupport/SharedSupport.dmg"
  [ -f "$_ss" ] && [ ! -L "$_ss" ] || { MM_VERIFY_ERROR="SharedSupport.dmg is missing or symlinked at $_ss (installer app $2). The expanded payload is incomplete; refusing it."; return 1; }
  _ss_bytes=$(file_size "$_ss")
  case "$_ss_bytes" in ''|*[!0-9]*) _ss_bytes=0 ;; esac
  [ "$_ss_bytes" -ge "$SHAREDSUPPORT_MIN_BYTES" ] || { MM_VERIFY_ERROR="SharedSupport.dmg (installer app $2) is $_ss_bytes bytes, below the $SHAREDSUPPORT_MIN_BYTES-byte floor for the Monterey $TARGET_OS payload. Refusing a truncated installer."; return 1; }
  _total=$(mm_app_total_bytes "$1") || { MM_VERIFY_ERROR="Cannot measure installer app ($2) total size at $1 with du. Refusing an unmeasured payload."; return 1; }
  [ "$_total" -le "$STAGE_INSTALLER_APP_BYTES" ] || { MM_VERIFY_ERROR="Installer app ($2) total allocated size is $_total bytes, above the $STAGE_INSTALLER_APP_BYTES-byte staging budget. Refusing it."; return 1; }
  echo "Verifying installer app identity ($2, Apple anchor) ..."
  codesign --verify --deep --strict -R="anchor apple" "$1" || { MM_VERIFY_ERROR="Installer app ($2) codesign verification against the Apple anchor FAILED at $1. Refusing to build media from it."; return 1; }
  mm_spctl_execute_gate "$1" "installer app ($2)" || return 1
  echo "Gate installer-app: PASS ($2 $1, version $INSTALLER_APP_VER = Monterey $TARGET_OS build $TARGET_BUILD, createinstallmedia executable, SharedSupport.dmg $_ss_bytes bytes, total $_total bytes within $STAGE_INSTALLER_APP_BYTES budget, Apple anchor verified)"
  return 0
}

# Verify OpenCore-Patcher.app at $1 ($2 = staged or destination):
# exact bundle name, version exactly $OCLP_VERSION, command-line
# binary present and executable, total within the
# $STAGE_OCLP_APP_BYTES staging budget, codesign deep/strict,
# spctl execute.
mm_verify_oclp_app() { # $1 app, $2 where
  MM_VERIFY_ERROR=""
  [ -d "$1" ] && [ ! -L "$1" ] || { MM_VERIFY_ERROR="OpenCore-Patcher.app ($2) is not a real folder at $1."; return 1; }
  case "$1" in
    *"/OpenCore-Patcher.app") : ;;
    *) MM_VERIFY_ERROR="OpenCore-Patcher app path ($2) '$1' is not 'OpenCore-Patcher.app'. Refusing any other app."; return 1 ;;
  esac
  OCLP_APP_VER=$(app_short_version "$1")
  [ "$OCLP_APP_VER" = "$OCLP_VERSION" ] || { MM_VERIFY_ERROR="OpenCore-Patcher.app version ($2) is '${OCLP_APP_VER:-unreadable}', not the pinned $OCLP_VERSION. Refusing to proceed with an unpinned OCLP app."; return 1; }
  [ -f "$1/Contents/MacOS/OpenCore-Patcher" ] && [ ! -L "$1/Contents/MacOS/OpenCore-Patcher" ] && [ -x "$1/Contents/MacOS/OpenCore-Patcher" ] || { MM_VERIFY_ERROR="OCLP command-line binary is missing, symlinked, or not executable inside OpenCore-Patcher.app ($2) $1. No GUI fallback exists in this package."; return 1; }
  _total=$(mm_app_total_bytes "$1") || { MM_VERIFY_ERROR="Cannot measure OpenCore-Patcher.app ($2) total size at $1 with du. Refusing an unmeasured payload."; return 1; }
  [ "$_total" -le "$STAGE_OCLP_APP_BYTES" ] || { MM_VERIFY_ERROR="OpenCore-Patcher.app ($2) total allocated size is $_total bytes, above the $STAGE_OCLP_APP_BYTES-byte staging budget. Refusing it."; return 1; }
  echo "Verifying OpenCore-Patcher.app identity ($2) ..."
  codesign --verify --deep --strict "$1" || { MM_VERIFY_ERROR="OpenCore-Patcher.app ($2) codesign verification FAILED at $1. Refusing to proceed with it."; return 1; }
  mm_spctl_execute_gate "$1" "OpenCore-Patcher.app ($2)" || return 1
  echo "Gate OCLP-app: PASS ($2 $1, version $OCLP_APP_VER, command-line binary executable, total $_total bytes within $STAGE_OCLP_APP_BYTES budget, codesign verified)"
  return 0
}

# Remove one package expansion folder. The path must be exactly
# $WORK_DIR/.expand-<name> and not a symlink; anything else is
# refused, never followed. User removal first, sudo only if the
# folder is not user-removable (admin prompt may appear).
# $2 = warn makes removal failure a warning (used only after a
# verified placement, where cleanup must not mask success; a
# leftover expansion folder is allowed by the work-dir content
# gate and credited in the next phase B staging budget).
mm_remove_expand_dir() { # $1 expand dir, $2 warn (optional)
  _warn="${2:-}"
  _expand_fail() {
    if [ "$_warn" = "warn" ]; then echo "WARN: $1"; return 1; fi
    mm_fail "$1"
  }
  case "$1" in
    "$WORK_DIR"/.expand-InstallAssistant|"$WORK_DIR"/.expand-OpenCore-Patcher) : ;;
    *) _expand_fail "Refusing to remove unexpected expansion path $1. Nothing was changed by this step."; return 1 ;;
  esac
  if [ -L "$WORK_DIR" ]; then _expand_fail "Staging work dir $WORK_DIR is a symlink. Refusing expansion writes through a redirect."; return 1; fi
  if [ -L "$1" ]; then _expand_fail "Expansion path $1 is a symlink. Refusing to follow or remove through a redirect; move it aside by hand and re-run."; return 1; fi
  [ -e "$1" ] || return 0
  if [ ! -d "$1" ]; then _expand_fail "Expansion path $1 exists and is not a folder. Refusing to remove it; move it aside by hand and re-run."; return 1; fi
  rm -rf "$1" 2>/dev/null
  if [ -e "$1" ]; then
    echo "Removing expansion folder $1 needs admin rights (admin password prompt is expected) ..."
    if [ -L "$1" ]; then _expand_fail "Expansion path $1 became a symlink. Refusing sudo removal through a redirect."; return 1; fi
    if ! sudo rm -rf "$1"; then _expand_fail "Cannot remove expansion folder $1. Report exactly."; return 1; fi
  fi
  if [ -e "$1" ]; then _expand_fail "Expansion folder $1 is still present after removal. Refusing to expand over it."; return 1; fi
  return 0
}

# Unique dated sibling name for move-aside: $1 base path,
# $2 tag (previous/failed). Prints a path that does not exist.
mm_aside_name() {
  _aside="$1.$2-$(date +%Y%m%d-%H%M%S)"
  _n=2
  while [ -e "$_aside" ] || [ -L "$_aside" ]; do
    _aside="$1.$2-$(date +%Y%m%d-%H%M%S)-$_n"
    _n=$(( _n + 1 ))
  done
  printf '%s' "$_aside"
}

# Move $1 to $2 (same volume rename expected). User move first;
# sudo only when the destination folder is not user-writable.
mm_move_path() { # $1 from, $2 to, $3 label
  if mv "$1" "$2" 2>/dev/null; then return 0; fi
  [ -e "$1" ] || return 1
  echo "$3 needs admin rights (admin password prompt is expected) ..."
  sudo mv "$1" "$2"
}

# Stage one app from its pinned package without running package
# scripts. $1 pkg, $2 bundle name, $3 destination app,
# $4 label, $5 expansion folder name (.expand-*),
# $6 verify function. Sets STAGED_BACKUP (empty when no
# pre-existing destination app). STOPs via mm_fail on any
# defect, with the prior destination app restored or intact and
# no EFI/carve/media change made by this step.
mm_stage_app_from_pkg() {
  _pkg="$1"; _bundle="$2"; _dest="$3"; _label="$4"; _expand="$WORK_DIR/$5"; _verify="$6"
  STAGED_BACKUP=""
  mm_recheck_staging_targets
  mm_remove_expand_dir "$_expand"
  echo "Expanding pinned $_label package payload without running package scripts: pkgutil --expand-full $_pkg $_expand (no admin password for expansion) ..."
  pkgutil --expand-full "$_pkg" "$_expand" || mm_fail "$_label package expansion failed. The destination app at $_dest was not touched and no volume or media change was made. Report the output above exactly."
  [ -d "$_expand" ] && [ ! -L "$_expand" ] || mm_fail "$_label expansion folder $_expand is missing or a symlink after pkgutil --expand-full. The destination app at $_dest was not touched."
  _matches=$(find "$_expand" -name "$_bundle" -type d -prune -print 2>/dev/null)
  _count=0
  if [ -n "$_matches" ]; then
    _count=$(printf '%s\n' "$_matches" | grep -c .)
  fi
  [ "$_count" = 1 ] || mm_fail "$_label expanded payload holds $_count folders named '$_bundle' under $_expand, expected exactly 1. Refusing to guess which bundle is the pinned app. The destination app at $_dest was not touched and no media was created. Matches: ${_matches:-none}"
  _staged="$_matches"
  echo "Gate expanded-bundle: PASS ($_label bundle located exactly once at $_staged)"
  if ! "$_verify" "$_staged" "staged"; then
    mm_fail "$MM_VERIFY_ERROR STOP before placement: the destination app at $_dest was not touched, the expanded payload is left at $_expand for inspection, and no volume or media change was made."
  fi
  _parent=$(dirname "$_dest")
  if [ ! -d "$_parent" ]; then
    mkdir -p "$_parent" 2>/dev/null
    if [ ! -d "$_parent" ]; then
      echo "Creating destination folder $_parent needs admin rights (admin password prompt is expected) ..."
      sudo mkdir -p "$_parent" || mm_fail "Cannot create destination folder $_parent for $_label. The staged app is left at $_staged; no volume or media change was made."
    fi
  fi
  [ -d "$_parent" ] && [ ! -L "$_parent" ] || mm_fail "Destination folder $_parent is not a real folder. Refusing placement of $_label through a redirect. The staged app is left at $_staged."
  mm_recheck_staging_targets
  if [ -e "$_dest" ] || [ -L "$_dest" ]; then
    [ ! -L "$_dest" ] || mm_fail "Pre-existing destination $_dest is a symlink. Refusing to move or replace through a redirect. The staged app is left at $_staged."
    STAGED_BACKUP=$(mm_aside_name "$_dest" "previous")
    echo "Pre-existing $_dest found; moving it aside to $STAGED_BACKUP (never merged, never deleted; a pre-existing app never bypasses the pin) ..."
    mm_move_path "$_dest" "$STAGED_BACKUP" "Moving the pre-existing $_label app aside" || mm_fail "Cannot move pre-existing $_dest aside to $STAGED_BACKUP. The pre-existing app is left in place and no media was created."
    [ -e "$STAGED_BACKUP" ] && [ ! -e "$_dest" ] || mm_fail "Move-aside of $_dest did not read back cleanly (backup $STAGED_BACKUP). STOP before placement; report exactly."
  fi
  echo "Placing verified $_label app at $_dest (admin password prompt may appear if the destination folder is not user-writable) ..."
  if ! mm_move_path "$_staged" "$_dest" "Placing the $_label app"; then
    if [ ! -e "$_dest" ]; then
      echo "Rename into place failed; copying with ditto instead ..."
      ditto "$_staged" "$_dest" 2>/dev/null || { echo "Copying the $_label app into place needs admin rights (admin password prompt is expected) ..."; sudo ditto "$_staged" "$_dest"; }
    fi
  fi
  if [ ! -d "$_dest" ]; then
    if [ -n "$STAGED_BACKUP" ] && [ -e "$STAGED_BACKUP" ] && [ ! -e "$_dest" ]; then
      mm_move_path "$STAGED_BACKUP" "$_dest" "Restoring the prior $_label app" || true
    fi
    mm_fail "Placing the $_label app at $_dest failed. Any prior app was restored to $_dest where possible (backup: ${STAGED_BACKUP:-none}); the staged app is left at $_staged and no media was created. Report exactly."
  fi
  if ! "$_verify" "$_dest" "destination"; then
    _failed=$(mm_aside_name "$_dest" "failed")
    echo "Destination verification failed; moving the placed app aside to $_failed and restoring any prior app ..."
    mm_move_path "$_dest" "$_failed" "Moving the failed $_label app aside" || mm_fail "$MM_VERIFY_ERROR Destination app at $_dest also could not be moved aside to $_failed. STOP; report both paths exactly. No media was created."
    if [ -n "$STAGED_BACKUP" ] && [ -e "$STAGED_BACKUP" ]; then
      mm_move_path "$STAGED_BACKUP" "$_dest" "Restoring the prior $_label app" || mm_fail "$MM_VERIFY_ERROR The failed app was moved to $_failed, but restoring the prior app from $STAGED_BACKUP to $_dest failed. STOP; report both paths exactly. No media was created."
      mm_fail "$MM_VERIFY_ERROR STOP: the placed app was moved aside to $_failed and the prior app was restored to $_dest. No volume or media change was made."
    fi
    mm_fail "$MM_VERIFY_ERROR STOP: the placed app was moved aside to $_failed; there was no prior app to restore. No volume or media change was made."
  fi
  mm_remove_expand_dir "$_expand" warn || echo "WARN: expansion folder $_expand was left in place after verified placement; it is package staging only and the next phase B run removes and recreates it."
  if [ -n "$STAGED_BACKUP" ]; then
    echo "Gate staged-placement: PASS ($_label app verified at $_dest; prior app retained at $STAGED_BACKUP, never deleted by this package)"
  else
    echo "Gate staged-placement: PASS ($_label app verified at $_dest; no pre-existing app was present)"
  fi
}

# Rig-layout inventory, space gate, and staging plan (0.2.2).
. "$RES/lib/space.sh"
