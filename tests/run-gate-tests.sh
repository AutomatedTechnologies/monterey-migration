#!/bin/bash
# Gate tests for MontereyMigration phases A/B/D, stubbed macOS commands
# and MONTEREY_TEST_* inventory hooks. Off-machine: proves gate logic,
# never rig behaviour.
set -u
BASE="$(cd "$(dirname "$0")/.." && pwd)"
RES="$BASE/monterey-migration/MontereyMigration.app/Contents/Resources"
PASS=0; FAIL=0

setup_case() {
  TMP="$(mktemp -d)"
  mkdir -p "$TMP/bin" "$TMP/home" "$TMP/state" "$TMP/work" "$TMP/stubstate"
  # Test-mode marker: without it every MONTEREY_TEST_* hook and path
  # redirect is inert (see lib/common.sh). One test removes it.
  touch "$TMP/home/.academy-monterey-migration-test-mode"
  cat > "$TMP/bin/pkgutil" <<'EOF'
#!/bin/bash
if [ "${STUB_SIGNER:-good}" = "bad" ]; then
  echo "Status: signed by a developer certificate issued by Apple for distribution"
  echo "Certificate Chain: Developer ID Installer: Someone Else (XXXXXXXXXX)"
  exit 0
fi
case "$2" in
  *OpenCore*) echo "Status: signed by a developer certificate issued by Apple for distribution"
    echo "Notarization: trusted by the Apple notary service"
    echo "Certificate Chain: Developer ID Installer: Mykola Grymalyuk (S74BDJXQMD)" ;;
  *) echo "Status: signed by Apple Software Signing"
    echo "Certificate Chain: Software Signing, Apple Code Signing Certification Authority, Apple Root CA" ;;
esac
EOF
  cat > "$TMP/bin/shasum" <<'EOF'
#!/bin/bash
if [ "${STUB_HASH:-good}" = "bad" ]; then echo "0000000000000000000000000000000000000000  $3"; exit 0; fi
case "$3" in
  *OpenCore*) echo "e4b65f633f97818b26135ba19e528e59dd100a986cf11bdcde62ef51f1e1603a  $3" ;;
  *InstallAssistant*) echo "c6c739887291bb4ac38f62e98a783ea078c7a529  $3" ;;
  *) echo "1111111111111111111111111111111111111111  $3" ;;
esac
EOF
  cat > "$TMP/bin/curl" <<'EOF'
#!/bin/bash
# Writes a small wrong-size file at the -o target.
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) shift ;; esac; done
printf 'stub-download' > "$out"
EOF
  cat > "$TMP/bin/diskutil" <<'EOF'
#!/bin/bash
case "$1" in
  info)
    key=$(printf '%s' "$2" | tr '/' '_')
    if [ -f "$STUB_STATE/info/$key.txt" ]; then
      if [ "${STUB_DRIFT:-0}" = 1 ] || [ "${STUB_DRIFT_FREE:-0}" = 1 ]; then
        case "$2" in
          */external1TB)
            n=0; [ -f "$STUB_STATE/drift-count" ] && n=$(cat "$STUB_STATE/drift-count")
            n=$(( n + 1 )); echo "$n" > "$STUB_STATE/drift-count"
            if [ "$n" -gt 1 ] && [ "${STUB_DRIFT_FREE:-0}" = 1 ]; then
              sed 's/700000000000/100000000000/' "$STUB_STATE/info/$key.txt"; exit 0
            fi
            if [ "$n" -gt 1 ]; then
              sed 's/UUID-EXT-1111/UUID-EXT-9999/' "$STUB_STATE/info/$key.txt"; exit 0
            fi ;;
        esac
      fi
      cat "$STUB_STATE/info/$key.txt"; exit 0
    fi
    case "$2" in
      /dev/disk5) printf '   Device Identifier:         disk5\n   Part of Whole:             disk5\n   Device Location:           External\n   Protocol:                  USB\n   Device / Media Name:       SanDisk Ultra\n   Disk Size:                 32.0 GB (32000000000 Bytes)\n' ;;
      /dev/disk1) printf '   Device Identifier:         disk1\n   Part of Whole:             disk1\n   Device Location:           Internal\n   Protocol:                  SATA\n   Device / Media Name:       APPLE SSD\n   Disk Size:                 60.0 GB (60000000000 Bytes)\n' ;;
      */usbvol|*/usbvol1) printf '   Device Identifier:         disk5s1\n   Part of Whole:             disk5\n   Device Location:           External\n   Protocol:                  USB\n' ;;
      */usbvol2) printf '   Device Identifier:         disk5s2\n   Part of Whole:             disk5\n   Device Location:           External\n   Protocol:                  USB\n' ;;
      */external1TB|*/wrongvol) printf '   Device Identifier:         disk2s2\n   Part of Whole:             disk2\n   Device Location:           External\n   Protocol:                  USB\n' ;;
      *) echo "stub diskutil info unexpected: $2" >&2; exit 1 ;;
    esac ;;
  list)
    if [ -n "${2:-}" ] && [ -f "$STUB_STATE/list-$2.txt" ]; then cat "$STUB_STATE/list-$2.txt"; exit 0; fi
    if [ -f "$STUB_STATE/list.txt" ]; then cat "$STUB_STATE/list.txt"; exit 0; fi
    printf '/dev/disk2 (external, physical):\n   0:      GUID_partition_scheme                        *1.0 TB     disk2\n   1:                        EFI EFI                     209.7 MB   disk2s1\n   3:                 Apple_APFS Container disk3         100.0 GB   disk2s3\n' ;;
  apfs)
    if [ "$2" = "list" ]; then
      [ -f "$STUB_STATE/apfs.txt" ] && cat "$STUB_STATE/apfs.txt"
      exit 0
    fi
    echo "$*" >> "$STUB_STATE/diskutil-calls"
    if [ "$2" = "addVolume" ]; then echo "Created new APFS Volume Monterey"; exit 0; fi
    exit 1 ;;
  resizeVolume)
    echo "$*" >> "$STUB_STATE/resize-calls"
    if [ -d "$STUB_STATE/after" ]; then cp -R "$STUB_STATE/after/." "$STUB_STATE/"; fi
    echo "Finished resizing"
    exit 0 ;;
  *) echo "stub diskutil unexpected: $*" >&2; exit 1 ;;
esac
EOF
  printf '#!/bin/bash\nexec "$@"\n' > "$TMP/bin/sudo"
  printf '#!/bin/bash\nexit 0\n' > "$TMP/bin/codesign"
  cat > "$TMP/bin/installer" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB_STATE/installer-calls"
exit 0
EOF
  cat > "$TMP/bin/defaults" <<'EOF'
#!/bin/bash
# defaults read <path-without-.plist> <key>: parse fixture XML plist.
[ "$1" = "read" ] || exit 1
f="$2.plist"; [ -f "$f" ] || exit 1
awk -v k="<key>$3</key>" 'index($0,k){getline; gsub(/.*<string>|<\/string>.*/,""); print; found=1; exit} END{exit !found}' "$f"
EOF
  printf '#!/bin/bash\necho "sleep 10"\n' > "$TMP/bin/pmset"
  chmod +x "$TMP/bin/"*
  # Good inventory defaults; cases override via EXTRA array.
  EXTRA=(
    MONTEREY_TEST_MODEL="MacBookAir5,2"
    MONTEREY_TEST_OS_VERSION="10.15.7"
    MONTEREY_TEST_OS_BUILD="19H15"
    MONTEREY_TEST_RAM_GB="4"
    MONTEREY_TEST_AC="yes"
    MONTEREY_TEST_FREE_GB="80"
    MONTEREY_TEST_BACKUP_AGE_DAYS="1"
    MONTEREY_TEST_CONTAINER="disk3"
    MONTEREY_TEST_BOOT_WHOLE="disk3"
    MONTEREY_EXTERNAL_MOUNT="$TMP/external1TB"
  )
}

run_phase() { # $1 script, $2 stdin
  printf '%s' "$2" | env -i PATH="$TMP/bin:/usr/bin:/bin" HOME="$TMP/home" \
    STUB_STATE="$TMP/stubstate" STUB_SIGNER="${STUB_SIGNER:-good}" STUB_HASH="${STUB_HASH:-good}" STUB_DRIFT="${STUB_DRIFT:-0}" STUB_DRIFT_FREE="${STUB_DRIFT_FREE:-0}" \
    MONTEREY_STATE_DIR="$TMP/state" MONTEREY_WORK_DIR="$TMP/work" \
    MONTEREY_TARGET_MOUNT="$TMP/Monterey" \
    "${EXTRA[@]}" bash "$RES/$1" 2>&1
  return $?
}
check() { if [ "$2" = 0 ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1"; [ -n "${MM_TEST_DEBUG:-}" ] && printf '%s\n' "${OUT:-}"; FAIL=$((FAIL+1)); fi; }
contains() { printf '%s' "$OUT" | grep -qF "$1"; }
sparse() { dd if=/dev/zero of="$1" bs=1 seek="$(( $2 - 1 ))" count=1 2>/dev/null; }
write_plist() { # $1 app dir, $2 version (empty = no plist at all)
  [ -n "$2" ] || return 0
  mkdir -p "$1/Contents"
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>\n<key>CFBundleShortVersionString</key>\n<string>%s</string>\n</dict></plist>\n' "$2" > "$1/Contents/Info.plist"
}
# Phase B armed fixtures: pinned-size sparse pkgs, pre-existing apps at
# the given versions, createinstallmedia stub, USB volume on disk5.
write_media_stub() { # $1 createinstallmedia path
  cat > "$1" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB_STATE/media-called"
echo "Install media now available"
EOF
  chmod +x "$1"
}
b_fixtures() { # $1 installer app version, $2 OCLP app version
  sparse "$TMP/work/OpenCore-Patcher.pkg" 738123145; sparse "$TMP/work/InstallAssistant.pkg" 12409187001
  mkdir -p "$TMP/Install macOS Monterey.app/Contents/Resources" "$TMP/OpenCore-Patcher.app" "$TMP/usbvol"
  write_media_stub "$TMP/Install macOS Monterey.app/Contents/Resources/createinstallmedia"
  write_plist "$TMP/Install macOS Monterey.app" "$1"
  write_plist "$TMP/OpenCore-Patcher.app" "$2"
  # Space-route staging copies on external1TB: pkgs in the staging
  # work dir, apps under external1TB/Applications.
  mkdir -p "$TMP/external1TB/MontereyMigrationWork" \
    "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/Resources" \
    "$TMP/external1TB/Applications/OpenCore-Patcher.app"
  sparse "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg" 738123145
  sparse "$TMP/external1TB/MontereyMigrationWork/InstallAssistant.pkg" 12409187001
  write_media_stub "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/Resources/createinstallmedia"
  write_plist "$TMP/external1TB/Applications/Install macOS Monterey.app" "$1"
  write_plist "$TMP/external1TB/Applications/OpenCore-Patcher.app" "$2"
  EXTRA+=(MONTEREY_USB_DEVICE="/dev/disk5" MONTEREY_USB_VOLUME="$TMP/usbvol"
    MONTEREY_INSTALLER_APP="$TMP/Install macOS Monterey.app" MONTEREY_OCLP_APP="$TMP/OpenCore-Patcher.app")
}
not_contains() { ! printf '%s' "$OUT" | grep -qF "$1"; }


# Layout fixture: recorded rig GPT (EFI | external1TB HFS+ | Catalina
# container | Ubuntu CoreStorage | Apple_Boot) with variants.
# LF_* variables parameterize; $1 = destination stubstate dir.
# LF_UBUNTU_ID / LF_CAT_CONTAINER / LF_CAT_PHYS simulate identifier
# renumbering after partition insertion. LF_MON_ORDER=after-cat or
# after-ubuntu puts a provisioned Monterey container in the wrong
# position. LF_DUP_CAT=1 adds a second Catalina-External volume.
layout_fixture() {
  _dest="$1"; mkdir -p "$_dest/info" "$TMP/external1TB"
  _ext_size="${LF_EXT_SIZE:-849900000000}"; _ext_free="${LF_EXT_FREE:-700000000000}"
  _cat_free="${LF_CAT_FREE:-12000000000}"; _cat_size="${LF_CAT_SIZE:-100000000000}"
  _mon="${LF_MON:-none}"; _order="${LF_ORDER:-normal}"
  _ubuntu_size="${LF_UBUNTU_SIZE:-49900000000}"; _mon_free="${LF_MON_FREE:-99000000000}"
  _ubuntu_id="${LF_UBUNTU_ID:-disk2s4}"; _cat_cont="${LF_CAT_CONTAINER:-disk3}"
  _cat_phys="${LF_CAT_PHYS:-disk2s3}"; _mon_cont="${LF_MON_CONTAINER:-disk4}"
  _mon_phys="${LF_MON_PHYS:-disk2s6}"; _mon_order="${LF_MON_ORDER:-normal}"
  {
    printf '/dev/disk0 (internal, physical):\n'
    printf '   0:      GUID_partition_scheme                        *60.1 GB    disk0\n'
    printf '   1:                        EFI EFI                     209.7 MB   disk0s1\n'
    printf '   2:          Apple_CoreStorage Macintosh HD            59.9 GB   disk0s2\n'
    printf '   3:                 Apple_Boot Recovery HD             650.0 MB   disk0s3\n\n'
    printf '/dev/disk2 (external, physical):\n'
    printf '   0:      GUID_partition_scheme                        *1.0 TB     disk2\n'
    printf '   1:                        EFI EFI                     209.7 MB   disk2s1\n'
    printf '   2:                  Apple_HFS external1TB             849.9 GB   disk2s2\n'
    if [ "$_order" = "ambiguous" ]; then
      printf '   3:          Apple_CoreStorage Ubuntu                  49.9 GB   %s\n' "$_ubuntu_id"
      printf '   4:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_cat_cont" "$_cat_phys"
    elif [ "$_order" = "no-ubuntu" ]; then
      printf '   3:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_cat_cont" "$_cat_phys"
    elif [ "$_mon" = "own" ] || [ "$_mon" = "multi" ]; then
      if [ "$_mon_order" = "after-cat" ]; then
        printf '   3:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_cat_cont" "$_cat_phys"
        printf '   4:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_mon_cont" "$_mon_phys"
        printf '   5:          Apple_CoreStorage Ubuntu                  49.9 GB   %s\n' "$_ubuntu_id"
      elif [ "$_mon_order" = "after-ubuntu" ]; then
        printf '   3:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_cat_cont" "$_cat_phys"
        printf '   4:          Apple_CoreStorage Ubuntu                  49.9 GB   %s\n' "$_ubuntu_id"
        printf '   5:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_mon_cont" "$_mon_phys"
      else
        printf '   3:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_mon_cont" "$_mon_phys"
        printf '   4:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_cat_cont" "$_cat_phys"
        printf '   5:          Apple_CoreStorage Ubuntu                  49.9 GB   %s\n' "$_ubuntu_id"
      fi
    else
      printf '   3:                 Apple_APFS Container %s         100.0 GB   %s\n' "$_cat_cont" "$_cat_phys"
      printf '   4:          Apple_CoreStorage Ubuntu                  49.9 GB   %s\n' "$_ubuntu_id"
    fi
    printf '   6:                 Apple_Boot Boot OS X               650.0 MB   disk2s5\n\n'
    printf '/dev/%s (synthesized):\n' "$_cat_cont"
    printf '   0:      APFS Container Scheme -                      +100.0 GB   %s\n' "$_cat_cont"
    printf '                                 Physical Store %s\n' "$_cat_phys"
    printf '   1:                APFS Volume Catalina-External       88.0 GB   %ss1\n' "$_cat_cont"
    if [ "$_mon" = "own" ] || [ "$_mon" = "multi" ]; then
      printf '\n/dev/%s (synthesized):\n' "$_mon_cont"
      printf '   0:      APFS Container Scheme -                      +100.0 GB   %s\n' "$_mon_cont"
      printf '                                 Physical Store %s\n' "$_mon_phys"
      printf '   1:                APFS Volume Monterey                1.0 GB   %ss1\n' "$_mon_cont"
    fi
  } > "$_dest/list.txt"
  {
    printf 'APFS Containers (2 found)\n|\n'
    printf '+-- Container %s UUID-CAT-CONT\n' "$_cat_cont"
    printf '    APFS Container Reference:     %s\n' "$_cat_cont"
    printf '    Size (Capacity Ceiling):      %s B (100.0 GB)\n' "$_cat_size"
    printf '    Capacity Not Allocated:       %s B (12.0 GB)\n' "$_cat_free"
    printf '    +-< Physical Store %s UUID-CAT-PHYS\n' "$_cat_phys"
    printf '    +-> Volume %ss1 UUID-CAT-VOL\n' "$_cat_cont"
    printf '        APFS Volume Disk (Role):   %ss1 (System)\n' "$_cat_cont"
    printf '        Name:                      Catalina-External (Case-insensitive)\n'
    printf '        Mount Point:               /\n'
    if [ "${LF_DUP_CAT:-0}" = 1 ]; then
      printf '    +-> Volume %ss9 UUID-CAT-DUP\n' "$_cat_cont"
      printf '        Name:                      Catalina-External (Case-insensitive)\n'
    fi
    if [ "$_mon" = "catalina" ] || [ "$_mon" = "multi" ]; then
      printf '    +-> Volume %ss2 UUID-MON-LEGACY\n' "$_cat_cont"
      printf '        Name:                      Monterey (Case-insensitive)\n'
    fi
    if [ "$_mon" = "own" ] || [ "$_mon" = "multi" ]; then
      printf '|\n+-- Container %s UUID-MON-CONT\n' "$_mon_cont"
      printf '    APFS Container Reference:     %s\n' "$_mon_cont"
      printf '    Size (Capacity Ceiling):      100000000000 B (100.0 GB)\n'
      printf '    Capacity Not Allocated:       %s B (99.0 GB)\n' "$_mon_free"
      printf '    +-< Physical Store %s UUID-MON-PHYS\n' "$_mon_phys"
      printf '    +-> Volume %ss1 UUID-MON-VOL\n' "$_mon_cont"
      printf '        Name:                      Monterey (Case-insensitive)\n'
      printf '        Mount Point:               /Volumes/Monterey\n'
    fi
  } > "$_dest/apfs.txt"
  _ext_key=$(printf '%s' "$TMP/external1TB" | tr '/' '_')
  {
    printf '   Device Identifier:         disk2s2\n'
    printf '   Part of Whole:             disk2\n'
    printf '   Device Location:           External\n'
    printf '   Protocol:                  USB\n'
    printf '   File System Personality:   Journaled HFS+\n'
    printf '   Volume Name:               external1TB\n'
    printf '   Mount Point:               %s\n' "$TMP/external1TB"
    printf '   Volume UUID:               UUID-EXT-1111\n'
    printf '   Disk Size:                 849.9 GB (%s Bytes)\n' "$_ext_size"
    printf '   Volume Free Space:         700.0 GB (%s Bytes)\n' "$_ext_free"
  } > "$_dest/info/$_ext_key.txt"
  {
    printf '   Device Identifier:         %s\n' "$_ubuntu_id"
    printf '   Part of Whole:             disk2\n'
    printf '   Device Location:           External\n'
    printf '   File System Personality:   Journaled HFS+\n'
    printf '   Volume Name:               Ubuntu\n'
    printf '   Disk Size:                 49.9 GB (%s Bytes)\n' "$_ubuntu_size"
  } > "$_dest/info/$_ubuntu_id.txt"
  {
    printf '   Device Identifier:         %ss1\n' "$_mon_cont"
    printf '   Part of Whole:             %s\n' "$_mon_cont"
    printf '   APFS Container:            %s\n' "$_mon_cont"
    printf '   File System Personality:   APFS\n'
    printf '   Volume Name:               Monterey\n'
  } > "$_dest/info/${_mon_cont}s1.txt"
  {
    printf '   Device Identifier:         %ss2\n' "$_cat_cont"
    printf '   Part of Whole:             %s\n' "$_cat_cont"
    printf '   APFS Container:            %s\n' "$_cat_cont"
    printf '   File System Personality:   APFS\n'
    printf '   Volume Name:               Monterey\n'
  } > "$_dest/info/${_cat_cont}s2.txt"
  LF_EXT_SIZE=""; LF_EXT_FREE=""; LF_CAT_FREE=""; LF_CAT_SIZE=""
  LF_MON=""; LF_ORDER=""; LF_UBUNTU_SIZE=""; LF_MON_FREE=""
  LF_UBUNTU_ID=""; LF_CAT_CONTAINER=""; LF_CAT_PHYS=""
  LF_MON_CONTAINER=""; LF_MON_PHYS=""; LF_MON_ORDER=""; LF_DUP_CAT=""
}

# 1 wrong model
setup_case; EXTRA+=(MONTEREY_TEST_MODEL="MacBookPro9,2"); OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
contains "built only for MacBookAir5,2" && [ $RC = 1 ]; check "wrong model -> STOP" $?
rm -rf "$TMP"
# 2 wrong starting OS
setup_case; EXTRA+=(MONTEREY_TEST_OS_VERSION="12.7.6"); OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
contains "Expected starting OS Catalina 10.15.x" && [ $RC = 1 ]; check "wrong OS phase A -> STOP" $?
rm -rf "$TMP"
# 3 no AC
setup_case; EXTRA+=(MONTEREY_TEST_AC="no"); OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
contains "Not on AC power" && [ $RC = 1 ]; check "no AC -> STOP" $?
rm -rf "$TMP"
# 4 insufficient space
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="30"); OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
contains "below the 60 GB floor" && contains "Run phase S first" && contains "choose S" && [ $RC = 1 ]; check "insufficient space -> STOP directing phase S" $?
rm -rf "$TMP"
# 5 dry-run A: PASS gates, writes no downloads
setup_case; OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
contains "DRY RUN complete. No changes made." && contains "Gate RAM: WARN" && \
  contains "Staging route: Catalina container" && contains "Gate staging-space: PASS" && \
  [ $RC = 0 ] && [ -z "$(ls -A "$TMP/work")" ]
check "correct inventory dry-run A -> PASS, no downloads" $?
rm -rf "$TMP"
# 6 pin failure: armed fetch returns wrong-size artifact
setup_case; OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
contains "pinned 738123145 bytes" && [ $RC = 1 ]; check "pin size failure -> STOP" $?
rm -rf "$TMP"
# 7 armed A happy: sparse pinned-size artifacts, stub hashes/signatures
setup_case; sparse "$TMP/work/OpenCore-Patcher.pkg" 738123145; sparse "$TMP/work/InstallAssistant.pkg" 12409187001
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
contains "Phase A resolved" && contains "Gate OCLP-signature: PASS" && contains "Gate installer-signature: PASS" && [ $RC = 0 ]
check "armed A pinned artifacts -> PASS" $?
rm -rf "$TMP"
# 8 signer mismatch
setup_case; STUB_SIGNER=bad; sparse "$TMP/work/OpenCore-Patcher.pkg" 738123145; sparse "$TMP/work/InstallAssistant.pkg" 12409187001
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
contains "signer does not match the pinned" && [ $RC = 1 ]; check "OCLP signer mismatch -> STOP" $?
STUB_SIGNER=good; rm -rf "$TMP"
# 9 ambiguous USB device
setup_case; OUT=$(run_phase Phase-B-Installer-Media.command "no
"); RC=$?
contains "Ambiguity is a STOP" && [ $RC = 1 ]; check "ambiguous USB device -> STOP" $?
rm -rf "$TMP"
# 10 internal USB device refused
setup_case; EXTRA+=(MONTEREY_USB_DEVICE="/dev/disk1"); OUT=$(run_phase Phase-B-Installer-Media.command "no
"); RC=$?
contains "not External" && [ $RC = 1 ]; check "internal device -> STOP" $?
rm -rf "$TMP"
# 11 B dry-run: fingerprint and USB volume named pre-ARM, nothing written
setup_case; mkdir -p "$TMP/usbvol"
EXTRA+=(MONTEREY_USB_DEVICE="/dev/disk5" MONTEREY_USB_VOLUME="$TMP/usbvol")
OUT=$(run_phase Phase-B-Installer-Media.command "no
"); RC=$?
contains "SanDisk Ultra" && contains "Gate USB-volume: PASS" && contains "DRY RUN complete" && [ $RC = 0 ] && [ ! -e "$TMP/stubstate/diskutil-calls" ] && [ ! -e "$TMP/stubstate/installer-calls" ]
check "B dry-run -> PASS, USB volume verified pre-ARM, no writes" $?
rm -rf "$TMP"
# 12 B armed happy with stubs (pre-existing correct apps: pinned pkgs
# are still installed over them, versions gated, media + volume exact)
setup_case; b_fixtures "17.7.61" "2.5.1"
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
/dev/disk5
"); RC=$?
contains "Phase B resolved" && contains "Gate USB-fingerprint: PASS" && \
  contains "Gate installer-app: PASS" && contains "Gate OCLP-app: PASS" && [ $RC = 0 ] && \
  grep -q -- "-pkg .*/InstallAssistant.pkg -target /" "$TMP/stubstate/installer-calls" && \
  grep -q -- "-pkg .*/OpenCore-Patcher.pkg -target /" "$TMP/stubstate/installer-calls" && \
  grep -q "createinstallmedia\|--volume" "$TMP/stubstate/media-called" && \
  grep -q "apfs addVolume disk3 APFS Monterey" "$TMP/stubstate/diskutil-calls"
check "B armed stubs -> pinned reinstall + version gates + media + volume PASS" $?
rm -rf "$TMP"
# 13 D PASS on Monterey mock
setup_case; mkdir -p "$TMP/JavaDistro.app"
EXTRA+=(MONTEREY_TEST_OS_VERSION="12.7.6" MONTEREY_TEST_OS_BUILD="21H1320"
  MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000
Metal Support: Metal 2" MONTEREY_TEST_CSR="System Integrity Protection status: disabled."
  MONTEREY_TEST_WIFI="Wi-Fi Status: Connected" MONTEREY_TEST_BLUETOOTH="Bluetooth Controller"
  MONTEREY_TEST_AUDIO="Built-in Output" MONTEREY_JAVADISTRO_APP="$TMP/JavaDistro.app")
OUT=$(run_phase Phase-D-Verify.command ""); RC=$?
contains "Phase D verdict: PASS" && contains "PASS: graphics" && [ $RC = 0 ]; check "D Monterey mock -> PASS" $?
rm -rf "$TMP"
# 14 D FAIL wrong OS
setup_case; EXTRA+=(MONTEREY_TEST_DISPLAY="Intel HD Graphics 4000 Metal" MONTEREY_TEST_CSR="disabled"
  MONTEREY_TEST_WIFI="Status: Connected" MONTEREY_TEST_BLUETOOTH="Bluetooth" MONTEREY_TEST_AUDIO="Built-in")
OUT=$(run_phase Phase-D-Verify.command ""); RC=$?
contains "FAIL: os-version" && [ $RC = 1 ]; check "D on Catalina -> FAIL" $?
rm -rf "$TMP"
# 15 D FAIL graphics without Metal (root patches wiped)
setup_case; EXTRA+=(MONTEREY_TEST_OS_VERSION="12.7.6" MONTEREY_TEST_OS_BUILD="21H1320"
  MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000" MONTEREY_TEST_CSR="disabled"
  MONTEREY_TEST_WIFI="Status: Connected" MONTEREY_TEST_BLUETOOTH="Bluetooth" MONTEREY_TEST_AUDIO="Built-in")
OUT=$(run_phase Phase-D-Verify.command ""); RC=$?
contains "FAIL: graphics" && [ $RC = 1 ]; check "D no Metal -> FAIL" $?
rm -rf "$TMP"
# 16 bash -n every script
OK=0
for f in "$RES"/*.command "$RES"/lib/*.sh "$BASE/monterey-migration/MontereyMigration.app/Contents/MacOS/MontereyMigration"; do
  bash -n "$f" || OK=1
done
check "bash -n all scripts" $OK
# 17 zip layout from final bytes
if [ -f "$BASE/MontereyMigration-0.2.0.zip" ]; then
  LIST=$(unzip -l "$BASE/MontereyMigration-0.2.0.zip")
  printf '%s' "$LIST" | grep -q "MontereyMigration.app/Contents/Info.plist" && \
  printf '%s' "$LIST" | grep -q "Phase-A-Fetch-Verify.command" && \
  printf '%s' "$LIST" | grep -q "Phase-B-Installer-Media.command" && \
  printf '%s' "$LIST" | grep -q "Phase-D-Verify.command" && \
  printf '%s' "$LIST" | grep -q "Phase-S-Space.command" && \
  printf '%s' "$LIST" | grep -q "lib/space.sh" && \
  printf '%s' "$LIST" | grep -q "MontereyMigration.icns" && \
  ! printf '%s' "$LIST" | grep -q "\.pkg"
  check "zip layout: app bundle, phases, icon, no redistributed pkg" $?
else
  check "zip layout: zip exists" 1
fi
# 18 zero literal corruption marker in docs
if grep -rF " ? " "$BASE/DESIGN.md" "$BASE/monterey-migration/README.md" "$BASE/monterey-migration/PIN.md" "$BASE/monterey-migration/PHASE-C.md" "$BASE/entry-copy-0.2.0.md" "$BASE/BUILD-REPORT-0.2.0.md" >/dev/null 2>&1; then
  check "zero literal corruption marker in docs" 1
else
  check "zero literal corruption marker in docs" 0
fi

# 19 D1: env USB volume on the wrong whole disk STOPs pre-ARM;
# createinstallmedia and installer stubs are never invoked
setup_case; b_fixtures "17.7.61" "2.5.1"; mkdir -p "$TMP/external1TB"
EXTRA+=(MONTEREY_USB_VOLUME="$TMP/external1TB")
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
/dev/disk5
"); RC=$?
contains "does not belong to the fingerprinted USB device" && not_contains "Type ARM" && \
  [ $RC = 1 ] && [ ! -e "$TMP/stubstate/media-called" ] && [ ! -e "$TMP/stubstate/installer-calls" ]
check "D1 env volume on wrong device -> STOP pre-ARM, media never invoked" $?
rm -rf "$TMP"
# 20 D2: zero mounted USB volumes STOP in the dry run, format remedy named
setup_case; mkdir -p "$TMP/volumes"
EXTRA+=(MONTEREY_USB_DEVICE="/dev/disk5" MONTEREY_VOLUMES_DIR="$TMP/volumes")
OUT=$(run_phase Phase-B-Installer-Media.command "no
"); RC=$?
contains "Found 0 mounted volumes" && contains "Disk Utility" && \
  contains "diskutil eraseDisk JHFS+ USBINSTALL GPT /dev/disk5" && \
  not_contains "Type ARM" && [ $RC = 1 ] && [ ! -e "$TMP/stubstate/installer-calls" ]
check "D2 zero USB volumes -> STOP in dry run with format remedy" $?
rm -rf "$TMP"
# 21 D2: two mounted USB volumes STOP in the dry run
setup_case; mkdir -p "$TMP/volumes/usbvol1" "$TMP/volumes/usbvol2"
EXTRA+=(MONTEREY_USB_DEVICE="/dev/disk5" MONTEREY_VOLUMES_DIR="$TMP/volumes")
OUT=$(run_phase Phase-B-Installer-Media.command "no
"); RC=$?
contains "Found 2 mounted volumes" && not_contains "Type ARM" && [ $RC = 1 ] && \
  [ ! -e "$TMP/stubstate/installer-calls" ]
check "D2 two USB volumes -> STOP in dry run" $?
rm -rf "$TMP"
# 22 D3: pre-existing wrong-version installer app: pinned pkg install
# is attempted over it, version gate STOPs, media never created
setup_case; b_fixtures "17.7.60" "2.5.1"
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
/dev/disk5
"); RC=$?
contains "Installer app version is '17.7.60'" && [ $RC = 1 ] && \
  grep -q "InstallAssistant.pkg" "$TMP/stubstate/installer-calls" && \
  [ ! -e "$TMP/stubstate/media-called" ]
check "D3 wrong-version installer app -> pinned reinstall attempted, STOP, no media" $?
rm -rf "$TMP"
# 23 D3: pre-existing empty OCLP app (no plist): pinned pkg install is
# attempted over it, unreadable version STOPs, media never created
setup_case; b_fixtures "17.7.61" ""
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
/dev/disk5
"); RC=$?
contains "OpenCore-Patcher.app version is 'unreadable'" && [ $RC = 1 ] && \
  grep -q "OpenCore-Patcher.pkg" "$TMP/stubstate/installer-calls" && \
  [ ! -e "$TMP/stubstate/media-called" ]
check "D3 empty OCLP app -> pinned reinstall attempted, STOP, no media" $?
rm -rf "$TMP"

# 24 D2 positive: single auto-discovered USB volume resolves and
# verifies in the dry run, pre-ARM, with no writes
setup_case; mkdir -p "$TMP/volumes/usbvol1"
EXTRA+=(MONTEREY_USB_DEVICE="/dev/disk5" MONTEREY_VOLUMES_DIR="$TMP/volumes")
OUT=$(run_phase Phase-B-Installer-Media.command "no
"); RC=$?
contains "Gate USB-volume: PASS" && contains "USB volume to erase: $TMP/volumes/usbvol1" && \
  contains "DRY RUN complete" && [ $RC = 0 ] && [ ! -e "$TMP/stubstate/installer-calls" ]
check "D2 single auto-discovered USB volume -> verified pre-ARM, no writes" $?
rm -rf "$TMP"


# 25 S recorded layout, armed: second-container plan, exact command,
# read-back PASS, marker removed, state completed
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
layout_fixture "$TMP/stubstate"
LF_MON=own LF_EXT_SIZE=749900000000 layout_fixture "$TMP/stubstate/after"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "diskutil resizeVolume disk2s2 749900000000B APFS Monterey 0b" && \
  contains "cannot grow into space freed before it" && \
  contains "Gate space-readback: PASS" && contains "Phase S resolved" && [ $RC = 0 ] && \
  grep -qx "resizeVolume disk2s2 749900000000B APFS Monterey 0b" "$TMP/stubstate/resize-calls" && \
  [ "$(wc -l < "$TMP/stubstate/resize-calls" | tr -d ' ')" = 1 ] && \
  [ ! -e "$TMP/external1TB/.AcademyMontereySpace" ] && \
  grep -q "SPACE_PHASE_COMPLETED" "$TMP/state/state.txt"
check "S recorded layout armed -> exact second-container command + read-back PASS" $?
rm -rf "$TMP"
# 26 S already provisioned: clean exit, no write
setup_case; LF_MON=own LF_EXT_SIZE=749900000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Already provisioned" && not_contains "Type ARM" && [ $RC = 0 ] && \
  [ ! -e "$TMP/stubstate/resize-calls" ]
check "S already provisioned -> clean exit, no write" $?
rm -rf "$TMP"
# 27 S Catalina container already at floor: unnecessary, no write
setup_case; LF_CAT_FREE=70000000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Space phase unnecessary" && not_contains "Type ARM" && [ $RC = 0 ] && \
  [ ! -e "$TMP/stubstate/resize-calls" ]
check "S Catalina free at floor -> unnecessary, no write" $?
rm -rf "$TMP"
# 28 S ambiguous partition order: STOP, order reported, no write
setup_case; LF_ORDER=ambiguous layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "not exactly external1TB -> Catalina container -> Ubuntu" && [ $RC = 1 ] && \
  [ ! -e "$TMP/stubstate/resize-calls" ]
check "S ambiguous order -> STOP" $?
rm -rf "$TMP"
# 29 S Ubuntu missing: STOP, no write
setup_case; LF_ORDER=no-ubuntu layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Ubuntu" && contains "STOP" && [ $RC = 1 ] && \
  [ ! -e "$TMP/stubstate/resize-calls" ]
check "S Ubuntu missing -> STOP" $?
rm -rf "$TMP"
# 30 S external1TB free insufficient: STOP with margin reasoning
setup_case; LF_EXT_FREE=100000000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "below the 150 GB required" && contains "50 GB margin" && [ $RC = 1 ] && \
  [ ! -e "$TMP/stubstate/resize-calls" ]
check "S external1TB free insufficient -> STOP" $?
rm -rf "$TMP"
# 31 S dry run writes nothing: resize stub never invoked, no marker
setup_case; layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command $'no\n'); RC=$?
contains "Planned command" && contains "DRY RUN complete. No changes made." && [ $RC = 0 ] && \
  [ ! -e "$TMP/stubstate/resize-calls" ] && [ ! -e "$TMP/external1TB/.AcademyMontereySpace" ]
check "S dry run -> plan printed, resizeVolume never invoked" $?
rm -rf "$TMP"
# 32 S fingerprint drift before write: STOP, no resize
setup_case; layout_fixture "$TMP/stubstate"; STUB_DRIFT=1
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "fingerprint drifted" && [ $RC = 1 ] && [ ! -e "$TMP/stubstate/resize-calls" ]
check "S fingerprint drift -> STOP before write" $?
STUB_DRIFT=0; rm -rf "$TMP"
# 33 S post-readback mismatch (Ubuntu size changed): STOP, one
# resize only, marker left, partial state recorded
setup_case; layout_fixture "$TMP/stubstate"
LF_MON=own LF_EXT_SIZE=749900000000 LF_UBUNTU_SIZE=40000000000 layout_fixture "$TMP/stubstate/after"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Read-back mismatch" && contains "Ubuntu size is 40000000000 bytes" && [ $RC = 1 ] && \
  [ "$(wc -l < "$TMP/stubstate/resize-calls" | tr -d ' ')" = 1 ] && \
  [ -e "$TMP/external1TB/.AcademyMontereySpace" ] && \
  grep -q "SPACE_PHASE_PARTIAL" "$TMP/state/state.txt"
check "S post-readback mismatch -> STOP, no retry, partial state" $?
rm -rf "$TMP"
# 34 A without provision, Catalina below floor: STOP directing S
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="12"); layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command $'no\n'); RC=$?
contains "below the 60 GB floor" && contains "Run phase S first" && \
  contains "choose S (space: shrink external1TB by 100 GB" && [ $RC = 1 ]
check "A without provision -> STOP directing phase S" $?
rm -rf "$TMP"
# 35 A with Monterey container at floor: proceeds past floor gate
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_EXT_SIZE=749900000000 LF_MON_FREE=100000000000 LF_EXT_FREE=55000000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command $'no\n'); RC=$?
contains "Gate free-space: PASS (100 GB free on target container disk4" && \
  contains "Staging route: external1TB" && contains "Gate staging-space: PASS" && \
  contains "DRY RUN complete" && [ $RC = 0 ]
check "A with Monterey container -> floor targets it, proceeds" $?
rm -rf "$TMP"
# 36 B with existing Monterey volume: no addVolume, media still built
setup_case; b_fixtures "17.7.61" "2.5.1"; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_EXT_SIZE=749900000000 LF_EXT_FREE=55000000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-B-Installer-Media.command $'ARM\n/dev/disk5\n'); RC=$?
contains "Phase B resolved" && contains "will not run addVolume" && [ $RC = 0 ] && \
  contains "Staging route: external1TB" && \
  grep -q -- "-pkg $TMP/external1TB/MontereyMigrationWork/InstallAssistant.pkg -target $TMP/external1TB" "$TMP/stubstate/installer-calls" && \
  grep -q -- "-pkg $TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg -target $TMP/external1TB" "$TMP/stubstate/installer-calls" && \
  grep -q "installer_app=\"$TMP/external1TB/Applications/Install macOS Monterey.app\"" "$TMP/state/state.txt" && \
  [ -e "$TMP/stubstate/media-called" ] && \
  { [ ! -e "$TMP/stubstate/diskutil-calls" ] || ! grep -q "addVolume" "$TMP/stubstate/diskutil-calls"; }
check "B existing Monterey volume -> reuse, no addVolume, apps staged on external1TB" $?
rm -rf "$TMP"
# 37 B multiple Monterey volumes: ambiguous STOP
setup_case; b_fixtures "17.7.61" "2.5.1"
LF_MON=multi LF_EXT_SIZE=749900000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-B-Installer-Media.command $'no\n'); RC=$?
contains "volumes named 'Monterey'" && [ $RC = 1 ]
check "B multiple Monterey volumes -> STOP" $?
rm -rf "$TMP"
# 38 S state guard: completed state without visible container
# refuses a second shrink
setup_case; layout_fixture "$TMP/stubstate"
printf 'state=SPACE_PHASE_COMPLETED version=0.2.0\n' > "$TMP/state/state.txt"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Refusing a second shrink" && [ $RC = 1 ] && [ ! -e "$TMP/stubstate/resize-calls" ]
check "S state guard -> no second shrink" $?
rm -rf "$TMP"
# 39 backup none wording: visible-to-this-system distinction and
# typed OVERRIDE still required
setup_case; EXTRA+=(MONTEREY_TEST_BACKUP_AGE_DAYS="none")
OUT=$(run_phase Phase-A-Fetch-Verify.command $'ARM\nno\n'); RC=$?
contains "no Time Machine backup is visible to this Catalina system" && \
  contains "does not prove no backup exists" && \
  contains "no earlier backup is claimed to cover" && [ $RC = 1 ]
check "backup none -> visibility distinction, OVERRIDE required" $?
rm -rf "$TMP"

# 40 D1 space-route A dry run, Catalina 12 GB free: staging planned
# on external1TB with the full budget gate PASS, nothing created
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_EXT_SIZE=749900000000 LF_MON_FREE=100000000000 LF_EXT_FREE=55000000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command $'no\n'); RC=$?
contains "Staging route: external1TB" && \
  contains "Staging plan: work dir $TMP/external1TB/MontereyMigrationWork" && \
  contains "Staging plan: installer app $TMP/external1TB/Applications/Install macOS Monterey.app" && \
  contains "32647310146 bytes required on external1TB; free there is 55000000000 bytes" && \
  contains "Gate staging-space: PASS" && contains "DRY RUN complete" && [ $RC = 0 ] && \
  [ ! -e "$TMP/external1TB/MontereyMigrationWork" ] && [ -z "$(ls -A "$TMP/work")" ]
check "D1 space A dry run Catalina 12 GB -> staging on external1TB, gate PASS" $?
rm -rf "$TMP"
# 41 D1 staging volume insufficient: STOP with figures before ARM
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_EXT_SIZE=749900000000 LF_MON_FREE=100000000000 LF_EXT_FREE=20000000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command $'ARM\n'); RC=$?
contains "Staging space insufficient on external1TB" && \
  contains "20000000000 bytes free, 32647310146 bytes required" && \
  not_contains "Type ARM" && [ $RC = 1 ] && [ ! -e "$TMP/external1TB/MontereyMigrationWork" ]
check "D1 staging insufficient -> STOP with figures, no ARM prompt" $?
rm -rf "$TMP"
# 42 D1 space-route A armed: artifacts verified in external staging,
# paths recorded in state, home work dir untouched
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_EXT_SIZE=749900000000 LF_MON_FREE=100000000000 LF_EXT_FREE=55000000000 layout_fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"
sparse "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg" 738123145
sparse "$TMP/external1TB/MontereyMigrationWork/InstallAssistant.pkg" 12409187001
OUT=$(run_phase Phase-A-Fetch-Verify.command $'ARM\n'); RC=$?
contains "Phase A resolved" && [ $RC = 0 ] && [ -z "$(ls -A "$TMP/work")" ] && \
  grep -q "staging_route=external1TB" "$TMP/state/state.txt" && \
  grep -q "work_dir=\"$TMP/external1TB/MontereyMigrationWork\"" "$TMP/state/state.txt" && \
  grep -q "installer_app=\"$TMP/external1TB/Applications/Install macOS Monterey.app\"" "$TMP/state/state.txt"
check "D1 space A armed -> staging on external1TB, paths recorded in state" $?
rm -rf "$TMP"
# 43 D2 renumbered read-back: Ubuntu disk2s4->disk2s7 and Catalina
# container disk3->disk5, sizes/order exact -> PASS, marker removed
setup_case; layout_fixture "$TMP/stubstate"
LF_MON=own LF_EXT_SIZE=749900000000 LF_UBUNTU_ID=disk2s7 LF_CAT_CONTAINER=disk5 LF_CAT_PHYS=disk2s8 layout_fixture "$TMP/stubstate/after"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Gate space-readback: PASS" && contains "Phase S resolved" && \
  contains "Ubuntu disk2s4 -> disk2s7" && contains "Catalina container disk3 -> disk5" && \
  [ $RC = 0 ] && [ ! -e "$TMP/external1TB/.AcademyMontereySpace" ] && \
  grep -q "SPACE_PHASE_COMPLETED" "$TMP/state/state.txt"
check "D2 renumbered identifiers, exact substance -> read-back PASS" $?
rm -rf "$TMP"
# 44 D2 renumbered but Ubuntu size wrong: still STOP, partial, marker
setup_case; layout_fixture "$TMP/stubstate"
LF_MON=own LF_EXT_SIZE=749900000000 LF_UBUNTU_ID=disk2s7 LF_CAT_CONTAINER=disk5 LF_CAT_PHYS=disk2s8 LF_UBUNTU_SIZE=40000000000 layout_fixture "$TMP/stubstate/after"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Read-back mismatch" && contains "Ubuntu size is 40000000000 bytes" && [ $RC = 1 ] && \
  [ -e "$TMP/external1TB/.AcademyMontereySpace" ] && grep -q "SPACE_PHASE_PARTIAL" "$TMP/state/state.txt"
check "D2 renumbered wrong-size -> STOP, partial state, marker left" $?
rm -rf "$TMP"
# 45 D2 post-state wrong order (Monterey after Catalina): STOP
setup_case; layout_fixture "$TMP/stubstate"
LF_MON=own LF_MON_ORDER=after-cat LF_EXT_SIZE=749900000000 layout_fixture "$TMP/stubstate/after"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Read-back mismatch" && contains "post-state order is not" && [ $RC = 1 ] && \
  [ -e "$TMP/external1TB/.AcademyMontereySpace" ] && grep -q "SPACE_PHASE_PARTIAL" "$TMP/state/state.txt"
check "D2 wrong post-state order -> STOP" $?
rm -rf "$TMP"
# 46 D2 reconciliation: already provisioned with orphaned marker and
# partial state -> marker cleaned, completion recorded, no shrink
setup_case; LF_MON=own LF_EXT_SIZE=749900000000 layout_fixture "$TMP/stubstate"
touch "$TMP/external1TB/.AcademyMontereySpace"
printf 'state=SPACE_PHASE_PARTIAL reason=readback-mismatch version=0.2.0\n' > "$TMP/state/state.txt"
OUT=$(run_phase Phase-S-Space.command $'no\n'); RC=$?
contains "Already provisioned" && contains "Reconciled: stale space-phase marker removed" && \
  [ $RC = 0 ] && [ ! -e "$TMP/external1TB/.AcademyMontereySpace" ] && \
  grep -q "SPACE_PHASE_COMPLETED reconciled=already-provisioned-rerun" "$TMP/state/state.txt" && \
  [ ! -e "$TMP/stubstate/resize-calls" ]
check "D2 already-provisioned re-run -> marker cleaned, completion recorded" $?
rm -rf "$TMP"
# 47 D3 boot container mismatch in phase S: STOP before ARM, no resize
setup_case; EXTRA+=(MONTEREY_TEST_CONTAINER="disk99"); layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "Boot container mismatch" && contains "booted from container disk99" && \
  not_contains "Type ARM" && [ $RC = 1 ] && [ ! -e "$TMP/stubstate/resize-calls" ]
check "D3 boot container mismatch S -> STOP" $?
rm -rf "$TMP"
# 48 D3 boot container mismatch in phase A: STOP, no staging plan
setup_case; EXTRA+=(MONTEREY_TEST_CONTAINER="disk99" MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_EXT_SIZE=749900000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command $'no\n'); RC=$?
contains "Boot container mismatch" && not_contains "Gate staging-space: PASS" && [ $RC = 1 ]
check "D3 boot container mismatch A -> STOP" $?
rm -rf "$TMP"
# 49 N1 whitespace-padded ARM does not arm
setup_case; OUT=$(run_phase Phase-A-Fetch-Verify.command $' ARM\n'); RC=$?
contains "Not armed. Exiting clean." && [ $RC = 0 ] && [ -z "$(ls -A "$TMP/work")" ]
check "N1 whitespace-padded ARM -> not armed" $?
rm -rf "$TMP"
# 50 N1 whitespace-padded OVERRIDE is refused
setup_case; EXTRA+=(MONTEREY_TEST_BACKUP_AGE_DAYS="none")
OUT=$(run_phase Phase-A-Fetch-Verify.command $'ARM\n OVERRIDE\n'); RC=$?
contains "no OVERRIDE" && [ $RC = 1 ] && [ -z "$(ls -A "$TMP/work")" ]
check "N1 whitespace-padded OVERRIDE -> refused" $?
rm -rf "$TMP"
# 51 N1 whitespace-padded menu choice chooses nothing
setup_case; OUT=$(run_phase MontereyMigration.command $' S\n'); RC=$?
contains "No phase chosen. Nothing was changed." && [ $RC = 0 ]
check "N1 whitespace-padded menu choice -> no phase" $?
rm -rf "$TMP"
# 52 N3 test hooks inert without the marker file: environment alone
# cannot fake the model or redirect the state dir
setup_case; rm -f "$TMP/home/.academy-monterey-migration-test-mode"
OUT=$(run_phase Phase-A-Fetch-Verify.command $'no\n'); RC=$?
contains "built only for MacBookAir5,2" && not_contains "DRY RUN complete" && [ $RC = 1 ] && \
  [ -f "$TMP/home/Library/Logs/AcademyMontereyMigration/state.txt" ] && [ ! -e "$TMP/state/state.txt" ]
check "N3 hooks inert without marker -> live reads, default state dir" $?
rm -rf "$TMP"
# 53 N4 duplicate Catalina-External volumes: STOP, no resize
setup_case; LF_DUP_CAT=1 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "found 2 APFS volumes named Catalina-External" && [ $RC = 1 ] && \
  [ ! -e "$TMP/stubstate/resize-calls" ]
check "N4 duplicate Catalina-External -> STOP" $?
rm -rf "$TMP"
# 54 N5 Monterey own-container in wrong position: phase A STOPs
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_MON_ORDER=after-ubuntu LF_EXT_SIZE=749900000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command $'no\n'); RC=$?
contains "not in the recorded adjacent position" && [ $RC = 1 ]
check "N5 Monterey container wrong position -> STOP in A" $?
rm -rf "$TMP"
# 55 N6 external1TB free space drops during ARM: recheck STOPs
setup_case; layout_fixture "$TMP/stubstate"; STUB_DRIFT_FREE=1
OUT=$(run_phase Phase-S-Space.command $'ARM\n'); RC=$?
contains "free space fell to" && [ $RC = 1 ] && [ ! -e "$TMP/stubstate/resize-calls" ]
check "N6 free-space drop before write -> STOP, no resize" $?
STUB_DRIFT_FREE=0; rm -rf "$TMP"
# 56 D1 phase B staging insufficient on external1TB: STOP before ARM,
# installer never invoked
setup_case; b_fixtures "17.7.61" "2.5.1"; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_EXT_SIZE=749900000000 LF_EXT_FREE=10000000000 layout_fixture "$TMP/stubstate"
OUT=$(run_phase Phase-B-Installer-Media.command $'ARM\n/dev/disk5\n'); RC=$?
contains "Staging space insufficient on external1TB" && \
  contains "10000000000 bytes free, 19500000000 bytes required" && \
  not_contains "Type ARM" && [ $RC = 1 ] && [ ! -e "$TMP/stubstate/installer-calls" ]
check "D1 B staging insufficient -> STOP before ARM, no installer" $?
rm -rf "$TMP"
# 57 D1 staging work dir holding owner data: STOP, nothing written
setup_case; EXTRA+=(MONTEREY_TEST_FREE_GB="12")
LF_MON=own LF_EXT_SIZE=749900000000 LF_EXT_FREE=55000000000 layout_fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"; touch "$TMP/external1TB/MontereyMigrationWork/owner-notes.txt"
OUT=$(run_phase Phase-A-Fetch-Verify.command $'ARM\n'); RC=$?
contains "not a MontereyMigration artifact" && not_contains "Type ARM" && [ $RC = 1 ] && \
  [ -e "$TMP/external1TB/MontereyMigrationWork/owner-notes.txt" ]
check "D1 staging work dir with owner file -> STOP" $?
rm -rf "$TMP"

echo "gate tests: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
