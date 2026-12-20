# common.sh — shared gates for MontereyMigration phases S/A/B/D (0.2.0).
# Bash 3.2 compatible (stock macOS). Sourced, never executed directly.
# Test hooks (off-machine gate tests only): MONTEREY_TEST_MODEL,
# MONTEREY_TEST_OS_VERSION, MONTEREY_TEST_OS_BUILD,
# MONTEREY_TEST_RAM_GB, MONTEREY_TEST_AC (yes/no),
# MONTEREY_TEST_FREE_GB, MONTEREY_TEST_BACKUP_AGE_DAYS (integer or
# "none"), MONTEREY_TEST_CONTAINER, MONTEREY_TEST_BOOT_WHOLE,
# MONTEREY_TEST_DISPLAY, MONTEREY_TEST_WIFI, MONTEREY_TEST_BLUETOOTH,
# MONTEREY_TEST_AUDIO, MONTEREY_TEST_CSR, and the path redirects
# MONTEREY_STATE_DIR, MONTEREY_WORK_DIR, MONTEREY_INSTALLER_APP,
# MONTEREY_OCLP_APP, MONTEREY_JAVADISTRO_APP, MONTEREY_VOLUMES_DIR,
# MONTEREY_TARGET_MOUNT, MONTEREY_EXTERNAL_MOUNT. Every one of those
# is INERT unless the test-mode marker file
# ~/.academy-monterey-migration-test-mode exists: environment alone
# cannot trigger them on the rig, and the marker must never be
# created there (see README). MONTEREY_USB_DEVICE and
# MONTEREY_USB_VOLUME are not test hooks; they are documented owner
# inputs naming the USB erase target, and both are fingerprinted and
# verified before ARM either way. Space-phase layout inventory and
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
    MONTEREY_TEST_FREE_GB MONTEREY_TEST_BACKUP_AGE_DAYS \
    MONTEREY_TEST_CONTAINER MONTEREY_TEST_BOOT_WHOLE \
    MONTEREY_TEST_DISPLAY MONTEREY_TEST_WIFI MONTEREY_TEST_BLUETOOTH \
    MONTEREY_TEST_AUDIO MONTEREY_TEST_CSR MONTEREY_STATE_DIR \
    MONTEREY_WORK_DIR MONTEREY_INSTALLER_APP MONTEREY_OCLP_APP \
    MONTEREY_JAVADISTRO_APP MONTEREY_VOLUMES_DIR \
    MONTEREY_TARGET_MOUNT MONTEREY_EXTERNAL_MOUNT
fi

MM_VERSION="0.2.0"
EXPECTED_MODEL="MacBookAir5,2"
TARGET_OS="12.7.6"
TARGET_BUILD="21H1320"
TARGET_VOLUME="Monterey"
MIN_FREE_GB=60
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
# that cannot hold it. On the space route the staging filesystem is
# external1TB, never the Catalina container (12 GB free on the rig);
# on the legacy route it is the Catalina container, whose 60 GB
# floor already exceeds this budget. See mm_staging_plan in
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
  mkdir -p "$STATE_DIR" || { echo "STOP: cannot create state dir $STATE_DIR"; exit 1; }
  LOG="$STATE_DIR/phase-$1.log"
  exec > >(tee -a "$LOG") 2>&1
  echo "=== MontereyMigration $MM_VERSION phase $1 — MacBookAir5,2 to macOS Monterey $TARGET_OS (build $TARGET_BUILD) ==="
  echo "Date: $(date)  Log: $LOG  State: $STATE"
  echo "PERMANENT FLAGS: Monterey is unsupported by Apple on this model; SIP stays lowered on the Monterey volume; root patches are wiped by macOS updates and must be reapplied; no delta updates; Monterey security updates ended 2024-07-29."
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
inv_free_gb() { # free GB on the boot volume container (target container)
  if [ -n "${MONTEREY_TEST_FREE_GB:-}" ]; then echo "$MONTEREY_TEST_FREE_GB";
  else
    _kb=$(df -k / 2>/dev/null | tail -1 | awk '{print $4}')
    case "$_kb" in ''|*[!0-9]*) echo 0; return ;; esac
    echo $(( _kb / 1048576 ))
  fi
}
inv_backup_age() { # prints integer days or "none"
  if [ -n "${MONTEREY_TEST_BACKUP_AGE_DAYS:-}" ]; then echo "$MONTEREY_TEST_BACKUP_AGE_DAYS"; return; fi
  _last=$(tmutil latestbackup 2>/dev/null || echo "")
  if [ -z "$_last" ]; then echo none; return; fi
  _d=$(printf '%s' "$_last" | grep -o '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]' | tail -1)
  if [ -z "$_d" ]; then echo none; return; fi
  _then=$(date -j -f "%Y-%m-%d" "$_d" +%s 2>/dev/null || echo "")
  if [ -z "$_then" ]; then echo none; return; fi
  _now=$(date +%s)
  echo $(( (_now - _then) / 86400 ))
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
# — never a hard stop). Sets MODEL OS_VER RAM_GB BACKUP_AGE
# CONTAINER BOOT_WHOLE and the legacy FREE_GB.
mm_gates_basic() {
  MODEL=$(inv_model); OS_VER=$(inv_os); RAM_GB=$(inv_ram_gb)
  FREE_GB=$(inv_free_gb); BACKUP_AGE=$(inv_backup_age)
  CONTAINER=$(inv_container); BOOT_WHOLE=$(inv_boot_whole)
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
  [ -n "$CONTAINER" ] || mm_fail "Cannot identify the APFS container of the Catalina boot volume. Refusing to guess where the Monterey volume would go. Nothing was changed."
  [ -n "$BOOT_WHOLE" ] || mm_fail "Cannot identify the boot disk. Refusing to guess which disk is internal. Nothing was changed."
}

# Backup recency gate line. "none" means no backup is visible to
# this Catalina system through tmutil; it does not prove no backup
# exists on another volume or system, and no earlier backup is
# claimed to cover the current Catalina system.
mm_gate_backup() {
  if [ "$BACKUP_AGE" = "none" ]; then
    echo "Gate backup: WARN — no Time Machine backup is visible to this Catalina system (tmutil found none). That does not prove no backup exists elsewhere, and no earlier backup is claimed to cover the current Catalina system. ARM will require a typed OVERRIDE."
  elif [ "$BACKUP_AGE" -gt "$BACKUP_MAX_AGE_DAYS" ] 2>/dev/null; then
    echo "Gate backup: WARN — latest backup visible to this system is ${BACKUP_AGE} days old (limit ${BACKUP_MAX_AGE_DAYS}). ARM will require a typed OVERRIDE."
  else
    echo "Gate backup: PASS (latest backup visible to this system is ${BACKUP_AGE} days old)"
  fi
}

# Gates for phases A and B: basic gates, layout inventory, target
# free-space floor (Monterey container when provisioned; phase S
# direction when not), staging plan and staging free-space gate on
# the actual staging filesystem, backup recency. BOOT_WHOLE is the
# boot volume's Part of Whole, which is the synthesized Catalina
# container disk, not a physical disk; physical-disk identity comes
# from the layout inventory (EXT_WHOLE, INTERNAL_WHOLE).
mm_gates_ab() {
  mm_gates_basic
  mm_layout_inventory
  if [ "$LAYOUT_OK" = 1 ]; then mm_layout_print; fi
  mm_space_gate_ab
  echo "Catalina container: $CONTAINER | target container: $TARGET_CONTAINER | boot container disk: $BOOT_WHOLE | backup age: $BACKUP_AGE"
  mm_staging_plan "$PHASE_LETTER"
  mm_gate_backup
}

# Typed ARM, then backup OVERRIDE if the backup gate warned.
# Returns 0 when armed, 1 when the operator declined (clean exit).
mm_arm() { # $1 = one-line plan summary
  echo "DRY RUN complete. No changes made."
  echo "Plan: $1"
  printf "Type ARM to proceed, anything else to stop: "
  # IFS= keeps leading/trailing whitespace, so a whitespace-padded
  # " ARM" or "ARM " is not ARM. The typed word must match exactly.
  IFS= read -r _ans || _ans=""
  if [ "$_ans" != "ARM" ]; then echo "Not armed. Exiting clean. Nothing was changed."; return 1; fi
  if [ "$BACKUP_AGE" = "none" ] || { [ "$BACKUP_AGE" != "none" ] && [ "$BACKUP_AGE" -gt "$BACKUP_MAX_AGE_DAYS" ] 2>/dev/null; }; then
    printf "Backup gate did not pass (age visible to this system: %s; none visible does not prove none exists, and no earlier backup is claimed to cover this Catalina system). Type OVERRIDE to proceed without a recent backup visible to this system: " "$BACKUP_AGE"
    IFS= read -r _ov || _ov=""
    [ "$_ov" = "OVERRIDE" ] || mm_fail "No recent backup visible to this system and no OVERRIDE. Nothing was changed."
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
  printf '%s' "$_sig" | grep -qi "notariz" || mm_fail "OpenCore-Patcher.pkg signature output does not state notarization. STOP — refusing to use it."
  echo "Gate OCLP-signature: PASS (signer and notarization match PIN.md)"
}

# Apple installer package signature gate.
mm_verify_installer_signature() { # $1 pkg path
  _sig=$(pkgutil --check-signature "$1" 2>&1) || mm_fail "pkgutil --check-signature failed for InstallAssistant.pkg. Output: $_sig STOP — signature unverifiable, refusing to use it."
  printf '%s\n' "$_sig"
  printf '%s' "$_sig" | grep -qi "Apple" || mm_fail "InstallAssistant.pkg signature output names no Apple signer. STOP — refusing to use it."
  echo "Gate installer-signature: PASS (Apple signer present)"
}

# Space-phase layout inventory and target-space gate (0.2.0).
. "$RES/lib/space.sh"
