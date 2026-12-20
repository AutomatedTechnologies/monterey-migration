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
    case "$2" in
      /dev/disk5) printf '   Device Identifier:         disk5\n   Part of Whole:             disk5\n   Device Location:           External\n   Protocol:                  USB\n   Device / Media Name:       SanDisk Ultra\n   Disk Size:                 32.0 GB (32000000000 Bytes)\n' ;;
      /dev/disk1) printf '   Device Identifier:         disk1\n   Part of Whole:             disk1\n   Device Location:           Internal\n   Protocol:                  SATA\n   Device / Media Name:       APPLE SSD\n   Disk Size:                 60.0 GB (60000000000 Bytes)\n' ;;
      */usbvol|*/usbvol1) printf '   Device Identifier:         disk5s1\n   Part of Whole:             disk5\n   Device Location:           External\n   Protocol:                  USB\n' ;;
      */usbvol2) printf '   Device Identifier:         disk5s2\n   Part of Whole:             disk5\n   Device Location:           External\n   Protocol:                  USB\n' ;;
      */external1TB|*/wrongvol) printf '   Device Identifier:         disk2s2\n   Part of Whole:             disk2\n   Device Location:           External\n   Protocol:                  USB\n' ;;
      *) echo "stub diskutil info unexpected: $2" >&2; exit 1 ;;
    esac ;;
  list)
    printf '/dev/disk2 (external, physical):\n   0:      GUID_partition_scheme                        *1.0 TB     disk2\n   1:                        EFI EFI                     209.7 MB   disk2s1\n   2:                  Apple_HFS external1TB             849.9 GB   disk2s2\n' ;;
  apfs)
    echo "$*" >> "$STUB_STATE/diskutil-calls"
    if [ "$2" = "addVolume" ]; then echo "Created new APFS Volume Monterey"; exit 0; fi
    exit 1 ;;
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
    MONTEREY_TEST_BOOT_WHOLE="disk2"
  )
}

run_phase() { # $1 script, $2 stdin
  printf '%s' "$2" | env -i PATH="$TMP/bin:/usr/bin:/bin" HOME="$TMP/home" \
    STUB_STATE="$TMP/stubstate" STUB_SIGNER="${STUB_SIGNER:-good}" STUB_HASH="${STUB_HASH:-good}" \
    MONTEREY_STATE_DIR="$TMP/state" MONTEREY_WORK_DIR="$TMP/work" \
    MONTEREY_TARGET_MOUNT="$TMP/Monterey" \
    "${EXTRA[@]}" bash "$RES/$1" 2>&1
  return $?
}
check() { if [ "$2" = 0 ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1"; FAIL=$((FAIL+1)); fi; }
contains() { printf '%s' "$OUT" | grep -qF "$1"; }
sparse() { dd if=/dev/zero of="$1" bs=1 seek="$(( $2 - 1 ))" count=1 2>/dev/null; }
write_plist() { # $1 app dir, $2 version (empty = no plist at all)
  [ -n "$2" ] || return 0
  mkdir -p "$1/Contents"
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>\n<key>CFBundleShortVersionString</key>\n<string>%s</string>\n</dict></plist>\n' "$2" > "$1/Contents/Info.plist"
}
# Phase B armed fixtures: pinned-size sparse pkgs, pre-existing apps at
# the given versions, createinstallmedia stub, USB volume on disk5.
b_fixtures() { # $1 installer app version, $2 OCLP app version
  sparse "$TMP/work/OpenCore-Patcher.pkg" 738123145; sparse "$TMP/work/InstallAssistant.pkg" 12409187001
  mkdir -p "$TMP/Install macOS Monterey.app/Contents/Resources" "$TMP/OpenCore-Patcher.app" "$TMP/usbvol"
  cat > "$TMP/Install macOS Monterey.app/Contents/Resources/createinstallmedia" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB_STATE/media-called"
echo "Install media now available"
EOF
  chmod +x "$TMP/Install macOS Monterey.app/Contents/Resources/createinstallmedia"
  write_plist "$TMP/Install macOS Monterey.app" "$1"
  write_plist "$TMP/OpenCore-Patcher.app" "$2"
  EXTRA+=(MONTEREY_USB_DEVICE="/dev/disk5" MONTEREY_USB_VOLUME="$TMP/usbvol"
    MONTEREY_INSTALLER_APP="$TMP/Install macOS Monterey.app" MONTEREY_OCLP_APP="$TMP/OpenCore-Patcher.app")
}
not_contains() { ! printf '%s' "$OUT" | grep -qF "$1"; }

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
contains "below the 60 GB floor" && [ $RC = 1 ]; check "insufficient space -> STOP" $?
rm -rf "$TMP"
# 5 dry-run A: PASS gates, writes no downloads
setup_case; OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
contains "DRY RUN complete. No changes made." && contains "Gate RAM: WARN" && [ $RC = 0 ] && [ -z "$(ls -A "$TMP/work")" ]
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
for f in "$RES"/*.command "$RES"/lib/common.sh "$BASE/monterey-migration/MontereyMigration.app/Contents/MacOS/MontereyMigration"; do
  bash -n "$f" || OK=1
done
check "bash -n all scripts" $OK
# 17 zip layout from final bytes
if [ -f "$BASE/MontereyMigration-0.1.0.zip" ]; then
  LIST=$(unzip -l "$BASE/MontereyMigration-0.1.0.zip")
  printf '%s' "$LIST" | grep -q "MontereyMigration.app/Contents/Info.plist" && \
  printf '%s' "$LIST" | grep -q "Phase-A-Fetch-Verify.command" && \
  printf '%s' "$LIST" | grep -q "Phase-B-Installer-Media.command" && \
  printf '%s' "$LIST" | grep -q "Phase-D-Verify.command" && \
  printf '%s' "$LIST" | grep -q "MontereyMigration.icns" && \
  ! printf '%s' "$LIST" | grep -q "\.pkg"
  check "zip layout: app bundle, phases, icon, no redistributed pkg" $?
else
  check "zip layout: zip exists" 1
fi
# 18 zero literal corruption marker in docs
if grep -rF " ? " "$BASE/DESIGN.md" "$BASE/monterey-migration/README.md" "$BASE/monterey-migration/PIN.md" "$BASE/monterey-migration/PHASE-C.md" >/dev/null 2>&1; then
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

echo "gate tests: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
