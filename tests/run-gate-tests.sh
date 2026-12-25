#!/bin/bash
# Gate tests for MontereyMigration 0.2.7 phases S/A/B/E/D + menu.
# Stubbed macOS commands; fixture is the real rig inventory read
# back 2026-12-20 02:04 EST (Catalina internal; external
# CoreStorage stacks external1TB + Ubuntu with booters; no APFS
# on the external disk before phase S). Off-machine: proves gate
# logic, never rig behaviour.
set -u
BASE="$(cd "$(dirname "$0")/.." && pwd)"
RES="$BASE/monterey-migration/MontereyMigration.app/Contents/Resources"
PASS=0; FAIL=0

setup_case() {
  TMP="$(mktemp -d)"
  mkdir -p "$TMP/bin" "$TMP/home" "$TMP/state" "$TMP/work" "$TMP/stubstate/info" "$TMP/external1TB" "$TMP/volumes"
  touch "$TMP/home/.academy-monterey-migration-test-mode"
  cat > "$TMP/bin/pkgutil" <<'EOF'
#!/bin/bash
# Script-free expansion fixture (0.2.7): --expand-full copies a
# synthetic payload template into the destination, which must
# not already exist, exactly as pkgutil requires. Defects are
# injected with STUB_EXPAND_DEFECT / STUB_SHARED_BYTES.
if [ "$1" = "--expand-full" ]; then
  echo "$*" >> "$STUB_STATE/pkgutil-expand-calls"
  if [ "${STUB_EXPAND_DEFECT:-none}" = "expand-fail" ]; then
    echo "stub pkgutil expand failure" >&2; exit 1
  fi
  [ ! -e "$3" ] || { echo "expand destination exists" >&2; exit 1; }
  mkdir -p "$3/Payload"
  case "$2" in
    *InstallAssistant*)
      cp -R "$STUB_STATE/templates/installer/." "$3/Payload/"
      app="$3/Payload/Applications/Install macOS Monterey.app"
      case "${STUB_EXPAND_DEFECT:-none}" in
        no-cim) rm -f "$app/Contents/Resources/createinstallmedia" ;;
        no-shared) rm -f "$app/Contents/SharedSupport/SharedSupport.dmg" ;;
        dup) mkdir -p "$3/Payload/elsewhere"; cp -R "$app" "$3/Payload/elsewhere/" ;;
        missing) rm -rf "$app" ;;
      esac
      if [ -d "$app" ] && [ "${STUB_EXPAND_DEFECT:-none}" != "no-shared" ]; then
        dd if=/dev/zero of="$app/Contents/SharedSupport/SharedSupport.dmg" bs=1 seek=$(( ${STUB_SHARED_BYTES:-12000000000} - 1 )) count=1 2>/dev/null
      fi ;;
    *OpenCore*)
      cp -R "$STUB_STATE/templates/oclp/." "$3/Payload/"
      if [ "${STUB_EXPAND_DEFECT:-none}" = "dup-oclp" ]; then
        mkdir -p "$3/Payload/elsewhere"
        cp -R "$3/Payload/Library/Application Support/Dortania/OpenCore-Patcher.app" "$3/Payload/elsewhere/"
      fi ;;
  esac
  exit 0
fi
if [ "${STUB_SIGNER:-good}" = "bad" ]; then
  echo "Status: signed by a developer certificate issued by Apple for distribution"
  echo "Certificate Chain: Developer ID Installer: Someone Else (XXXXXXXXXX)"
  exit 0
fi
case "$2" in
  *OpenCore*) echo "Status: signed by a developer certificate issued by Apple for distribution"
    echo "Certificate Chain: Developer ID Installer: Mykola Grymalyuk (S74BDJXQMD)" ;;
  *) echo "Status: signed by Apple Software Signing"
    echo "Certificate Chain: Software Signing, Apple Code Signing Certification Authority, Apple Root CA" ;;
esac
EOF
  cat > "$TMP/bin/spctl" <<'EOF'
#!/bin/bash
# Rig-verbatim 2026-12-24: accepted / source=Notarized Developer ID
for last; do :; done
if [ "${STUB_SPCTL:-good}" = "bad" ]; then
  echo "$last: rejected" >&2
  echo "source=no usable signature" >&2
  exit 3
fi
echo "$last: accepted" >&2
echo "source=Notarized Developer ID" >&2
exit 0
EOF
  chmod +x "$TMP/bin/spctl"
  cat > "$TMP/bin/shasum" <<'EOF'
#!/bin/bash
# Pinned pkgs return pinned hashes; everything else hashes for real
# so phase B EFI read-back compares actual copied bytes.
algo="$2"; file="$3"
if [ "${STUB_HASH:-good}" = "bad" ]; then echo "0000000000000000000000000000000000000000  $file"; exit 0; fi
case "$file" in
  *OpenCore-Patcher.pkg) echo "e4b65f633f97818b26135ba19e528e59dd100a986cf11bdcde62ef51f1e1603a  $file" ;;
  *InstallAssistant.pkg) echo "c6c739887291bb4ac38f62e98a783ea078c7a529  $file" ;;
  *) /usr/bin/shasum -a "$algo" "$file" ;;
esac
EOF
  cat > "$TMP/bin/curl" <<'EOF'
#!/bin/bash
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) shift ;; esac; done
printf 'stub-download' > "$out"
EOF
  cat > "$TMP/bin/diskutil" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB_STATE/diskutil-calls"
case "$1" in
  info)
    key=$(printf '%s' "$2" | tr '/' '_')
    if [ -f "$STUB_STATE/info/$key.txt" ]; then
      case "$2" in
        */external1TB)
          if [ "${STUB_DRIFT:-0}" = 1 ]; then
            n=0; [ -f "$STUB_STATE/drift-count" ] && n=$(cat "$STUB_STATE/drift-count")
            n=$(( n + 1 )); echo "$n" > "$STUB_STATE/drift-count"
            if [ "$n" -gt 1 ]; then
              sed 's/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE/AAAAAAAA-BBBB-CCCC-DDDD-FFFFFFFFFFFF/' "$STUB_STATE/info/$key.txt"; exit 0
            fi
          fi ;;
      esac
      cat "$STUB_STATE/info/$key.txt"; exit 0
    fi
    case "$2" in
      /dev/disk0) printf '   Device Identifier:         disk0\n   Part of Whole:             disk0\n   Device Location:           Internal\n   Protocol:                  SATA\n   Device / Media Name:       APPLE SSD\n   Disk Size:                 60.7 GB (60700000000 Bytes)\n' ;;
      /dev/disk2) printf '   Device Identifier:         disk2\n   Part of Whole:             disk2\n   Device Location:           External\n   Protocol:                  SATA\n   Device / Media Name:       External HDD\n   Disk Size:                 1.0 TB (1000000000000 Bytes)\n' ;;
      /dev/disk5) printf '   Device Identifier:         disk5\n   Part of Whole:             disk5\n   Device Location:           External\n   Protocol:                  SATA\n   Device / Media Name:       external1TB\n   Disk Size:                 949.5 GB (949500000000 Bytes)\n' ;;
      *) echo "stub diskutil info unexpected: $2" >&2; exit 1 ;;
    esac ;;
  list)
    if [ -n "${2:-}" ] && [ "$2" != "external" ]; then
      [ -f "$STUB_STATE/list.txt" ] && cat "$STUB_STATE/list.txt"; exit 0
    fi
    [ -f "$STUB_STATE/list.txt" ] && cat "$STUB_STATE/list.txt"; exit 0 ;;
  apfs)
    if [ "$2" = "list" ]; then [ -f "$STUB_STATE/apfs.txt" ] && cat "$STUB_STATE/apfs.txt"; exit 0; fi
    if [ "$2" = "resizeContainer" ]; then
      echo "$*" >> "$STUB_STATE/resizecontainer-calls"
      if [ -d "$STUB_STATE/after" ]; then cp -R "$STUB_STATE/after/." "$STUB_STATE/"; fi
      if [ "${STUB_RESIZE_FAIL:-0}" = 1 ]; then echo "Error: stub resizeContainer failure" >&2; exit 1; fi
      echo "Finished resizing"; exit 0
    fi
    echo "$*" >> "$STUB_STATE/addvolume-calls"; exit 1 ;;
  coreStorage)
    if [ "$2" = "list" ]; then
      if [ "${STUB_DRIFT_CONVERSION:-0}" = 1 ]; then
        n=0; [ -f "$STUB_STATE/cs-count" ] && n=$(cat "$STUB_STATE/cs-count")
        n=$(( n + 1 )); echo "$n" > "$STUB_STATE/cs-count"
        if [ "$n" -gt 1 ]; then sed 's/Conversion Status:       Complete/Conversion Status:       Converting (forward)/' "$STUB_STATE/cs.txt"; exit 0; fi
      fi
      [ -f "$STUB_STATE/cs.txt" ] && cat "$STUB_STATE/cs.txt"; exit 0; fi
    if [ "$2" = "resizePV" ]; then
      echo "$*" >> "$STUB_STATE/resizepv-calls"
      if [ -d "$STUB_STATE/after" ]; then cp -R "$STUB_STATE/after/." "$STUB_STATE/"; fi
      if [ "${STUB_RESIZE_FAIL:-0}" = 1 ]; then echo "Error: stub resizePV failure" >&2; exit 1; fi
      echo "Finished resizing"; exit 0
    fi
    if [ "$2" = "resizeStack" ]; then
      echo "$*" >> "$STUB_STATE/resize-calls"
      if [ -d "$STUB_STATE/after" ]; then cp -R "$STUB_STATE/after/." "$STUB_STATE/"; fi
      if [ "${STUB_RESIZE_FAIL:-0}" = 1 ]; then echo "Error: stub resizeStack failure" >&2; exit 1; fi
      echo "Finished resizing"; exit 0
    fi
    echo "stub coreStorage unexpected: $*" >&2; exit 1 ;;
  resizeVolume)
    echo "$*" >> "$STUB_STATE/plain-resize-calls"; exit 1 ;;
  mount)
    echo "$*" >> "$STUB_STATE/mount-calls"
    key=$(printf '%s' "$2" | tr '/' '_')
    if [ -f "$STUB_STATE/info/$key.txt" ]; then
      vp=$(cat "$STUB_STATE/volumes-path" 2>/dev/null || echo "$STUB_STATE/volumes-link")
      vname=$(awk -F': +' '/Volume Name:/ {print $2; exit}' "$STUB_STATE/info/$key.txt")
      [ -n "$vname" ] || vname="EFI"
      mkdir -p "$vp/$vname"
      if grep -q '^   Mount Point:' "$STUB_STATE/info/$key.txt"; then
        sed "s|^   Mount Point:.*|   Mount Point:               $vp/$vname|" "$STUB_STATE/info/$key.txt" > "$STUB_STATE/info/$key.txt.new"
      else
        cp "$STUB_STATE/info/$key.txt" "$STUB_STATE/info/$key.txt.new"
        printf '   Mount Point:               %s/%s\n' "$vp" "$vname" >> "$STUB_STATE/info/$key.txt.new"
      fi
      mv "$STUB_STATE/info/$key.txt.new" "$STUB_STATE/info/$key.txt"
    fi
    echo "Volume on $2 mounted"; exit 0 ;;
  umount) echo "$*" >> "$STUB_STATE/umount-calls"; echo "unmounted"; exit 0 ;;
  eraseDisk|eraseVolume)
    echo "$*" >> "$STUB_STATE/erase-calls"; exit 1 ;;
  *) echo "stub diskutil unexpected: $*" >&2; exit 1 ;;
esac
EOF
  cat > "$TMP/bin/df" <<'EOF'
#!/bin/bash
n=0; [ -f "$STUB_STATE/df-count" ] && n=$(cat "$STUB_STATE/df-count")
n=$(( n + 1 )); echo "$n" > "$STUB_STATE/df-count"
kb=824900000
[ -f "$STUB_STATE/df-free-kb" ] && kb=$(cat "$STUB_STATE/df-free-kb")
if [ "${STUB_DRIFT_FREE:-0}" = 1 ] && [ "$n" -gt 1 ]; then kb=100000000; fi
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
echo "/dev/disk5 927000000 100000000 $kb 10% $2"
EOF
  cat > "$TMP/bin/tmutil" <<'EOF'
#!/bin/bash
case "$1" in
  destinationinfo) [ -f "$STUB_STATE/tm-dest.txt" ] && cat "$STUB_STATE/tm-dest.txt"; exit 0 ;;
  latestbackup) [ -f "$STUB_STATE/tm-latest.txt" ] && cat "$STUB_STATE/tm-latest.txt"; exit 0 ;;
esac
exit 0
EOF
  printf '#!/bin/bash\nexec "$@"\n' > "$TMP/bin/sudo"
  printf '#!/bin/bash\nif [ "${STUB_CODESIGN:-good}" = "bad" ]; then echo "stub codesign rejection" >&2; exit 1; fi\nexit 0\n' > "$TMP/bin/codesign"
  printf '#!/bin/bash\necho "$*" >> "$STUB_STATE/installer-calls"\nexit 0\n' > "$TMP/bin/installer"
  cat > "$TMP/bin/defaults" <<'EOF'
#!/bin/bash
[ "$1" = "write" ] && exit 0
[ "$1" = "read" ] || exit 1
f="$2.plist"; [ -f "$f" ] || exit 1
awk -v k="<key>$3</key>" 'index($0,k){getline; gsub(/.*<string>|<\/string>.*/,""); print; found=1; exit} END{exit !found}' "$f"
EOF
  printf '#!/bin/bash\necho "AC Power"\n' > "$TMP/bin/pmset"
  cat > "$TMP/bin/plutil" <<'EOF'
#!/bin/bash
# Emulate plutil -convert xml1 -o - FILE by emitting FILE bytes.
# Never fabricate config values: the config-semantics gate must
# read what the stub OCLP build actually wrote.
if [ "$1" = "-convert" ]; then
  for last; do :; done
  cat "$last"; exit $?
fi
echo "stub plutil unexpected: $*" >&2; exit 1
EOF
  printf '#!/bin/bash\ncp -R "$1" "$2"\n' > "$TMP/bin/ditto"
  chmod +x "$TMP/bin/"*
  # Default Time Machine: destination on a separate backup
  # volume (off the surgery disk), latest today. Same-disk
  # destinations are exercised by dedicated cases below.
  mkdir -p "$TMP/backupvol"
  printf '====================================================\nName          : Backup\nKind          : Local\nMount Point   : %s\nID            : A837391C-5804-4F81-87BA-B876EB296304\n' "$TMP/backupvol" > "$TMP/stubstate/tm-dest.txt"
  printf '%s/Backups.backupdb/TestMac/%s-120000\n' "$TMP/backupvol" "$(date +%Y-%m-%d)" > "$TMP/stubstate/tm-latest.txt"
  EXTRA=(
    MONTEREY_TEST_MODEL="MacBookAir5,2"
    MONTEREY_TEST_OS_VERSION="10.15.8"
    MONTEREY_TEST_OS_BUILD="19H2026"
    MONTEREY_TEST_RAM_GB="4"
    MONTEREY_TEST_AC="yes"
    MONTEREY_TEST_CONTAINER="disk1"
    MONTEREY_TEST_BOOT_WHOLE="disk1"
    MONTEREY_EXTERNAL_MOUNT="$TMP/external1TB"
    MONTEREY_TEST_ADMIN="yes"
    MONTEREY_VOLUMES_DIR="$TMP/volumes"
  )
  STUB_DRIFT=0; STUB_DRIFT_FREE=0; STUB_DRIFT_CONVERSION=0; STUB_RESIZE_FAIL=0; STUB_SIGNER=good; STUB_HASH=good; STUB_OCLP_MODE=good; STUB_SPCTL=good; STUB_EXPAND_DEFECT=none; STUB_SHARED_BYTES=12000000000; STUB_CODESIGN=good
}

run_phase() { # $1 script, $2 stdin
  printf '%s' "$2" | env -i PATH="$TMP/bin:/usr/bin:/bin" HOME="$TMP/home" \
    STUB_STATE="$TMP/stubstate" STUB_SIGNER="$STUB_SIGNER" STUB_HASH="$STUB_HASH" \
    STUB_DRIFT="$STUB_DRIFT" STUB_DRIFT_FREE="$STUB_DRIFT_FREE" STUB_DRIFT_CONVERSION="$STUB_DRIFT_CONVERSION" STUB_RESIZE_FAIL="$STUB_RESIZE_FAIL" \
    STUB_OCLP_MODE="$STUB_OCLP_MODE" STUB_SPCTL="$STUB_SPCTL" \
    STUB_EXPAND_DEFECT="$STUB_EXPAND_DEFECT" STUB_SHARED_BYTES="$STUB_SHARED_BYTES" STUB_CODESIGN="$STUB_CODESIGN" \
    MONTEREY_STATE_DIR="$TMP/state" MONTEREY_WORK_DIR="$TMP/work" \
    MONTEREY_TARGET_MOUNT="$TMP/Monterey" \
    "${EXTRA[@]}" bash "$RES/$1" 2>&1
  return $?
}
check() { if [ "$2" = 0 ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1"; [ -n "${MM_TEST_DEBUG:-}" ] && printf '%s\n' "${OUT:-}"; FAIL=$((FAIL+1)); fi; }
contains() { printf '%s' "$OUT" | grep -qF "$1"; }
not_contains() { ! printf '%s' "$OUT" | grep -qF "$1"; }
sparse() { dd if=/dev/zero of="$1" bs=1 seek="$(( $2 - 1 ))" count=1 2>/dev/null; }
write_plist() {
  [ -n "$2" ] || return 0
  mkdir -p "$1/Contents"
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>\n<key>CFBundleShortVersionString</key>\n<string>%s</string>\n</dict></plist>\n' "$2" > "$1/Contents/Info.plist"
}

# Fixture generator: real rig inventory, parameterized.
# $1 = stubstate dest dir. F_STATE: pre|post1|post2|old|dup-ext|
# no-ubuntu|shrunk|mon-internal|dup-mon|post-lowfree|wrong-order|
# renumbered|post-ubuntu-changed. F_EXT_FREE_KB overrides df free.
fixture() {
  F_DEST="$1" F_TMP="$TMP" F_STATE="${F_STATE:-pre}" F_EXT_CONVERSION="${F_EXT_CONVERSION:-Complete|-none-}" python3 - <<'PYEOF'
import os, pathlib
dest = pathlib.Path(os.environ["F_DEST"]); tmp = os.environ["F_TMP"]
state = os.environ["F_STATE"]
(dest/"info").mkdir(parents=True, exist_ok=True)
# identifiers (renumbered variant shifts everything)
ids = dict(int_whole="disk0", int_efi="disk0s1", boot_phys="disk0s2", boot_cont="disk1",
           data="disk1s1", preboot="disk1s2", recovery="disk1s3", vm="disk1s4", boot_vol="disk1s5",
           ext_whole="disk2", ext_efi="disk2s1", ext_pv="disk2s2", boot1="disk2s6",
           ub_pv="disk2s3", boot2="disk2s4", ub_lv="disk3", image="disk4", ext_lv="disk5",
           mon_phys="disk2s7", mon_cont="disk6", mon_vol="disk6s1")
if state == "renumbered":
    ids = dict(int_whole="disk3", int_efi="disk3s1", boot_phys="disk3s2", boot_cont="disk4",
               data="disk4s1", preboot="disk4s2", recovery="disk4s3", vm="disk4s4", boot_vol="disk4s5",
               ext_whole="disk5", ext_efi="disk5s1", ext_pv="disk5s2", boot1="disk5s6",
               ub_pv="disk5s3", boot2="disk5s4", ub_lv="disk6", image="disk7", ext_lv="disk8",
               mon_phys="disk5s7", mon_cont="disk9", mon_vol="disk9s1")
U = dict(ext_lvg="11111111-2222-3333-4444-555555555555",
         ext_pv="22222222-3333-4444-5555-666666666666",
         ext_lv="33333333-4444-5555-6666-777777777777",
         ub_lvg="44444444-5555-6666-7777-888888888888",
         ub_pv="55555555-6666-7777-8888-999999999999",
         ub_lv="66666666-7777-8888-9999-AAAAAAAAAAAA",
         vol="AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")
post = state in ("post1","post2","post-lowfree","wrong-order","post-ubuntu-changed","post-inst","post-inst-media","post-inst-badfs","post-inst-small")
inst = state in ("post-inst","post-inst-media","post-inst-badfs","post-inst-small")
inst_name = "Install macOS Monterey" if state=="post-inst-media" else "MontereyInstaller"
inst_size_b = 8000000000 if state=="post-inst-small" else 20000000000
inst_fs = "APFS" if state=="post-inst-badfs" else "Journaled HFS+"
mon_ceil_b = 80000000000 if inst else 100000000000
partial = state == "partial"
ext_pv_b = 849900000000 if post or state=="shrunk" else 949900000000
ext_lv_b = 849500000000 if post or state=="shrunk" or partial else 949500000000
ext_lvg_free_b = 100400000000 if partial else 400000000
ext_conv = os.environ.get("F_EXT_CONVERSION", "Complete|-none-").split("|",1)
ub_pv_b = 39900000000 if state=="post-ubuntu-changed" else 49900000000
ub_lv_b = 39500000000 if state=="post-ubuntu-changed" else 49500000000
ext_free_b = 724900000000 if post or partial else 824900000000
mon_free_b = 30000000000 if state=="post-lowfree" else (79000000000 if inst else 99000000000)
def gb(b): return f"{b/1e9:.1f} GB"
L = []
L.append(f"/dev/{ids['int_whole']} (internal, physical):")
L.append(f"   0:      GUID_partition_scheme                        *60.7 GB    {ids['int_whole']}")
L.append(f"   1:                        EFI EFI                     209.7 MB   {ids['int_efi']}")
L.append(f"   2:                 Apple_APFS Container {ids['boot_cont']}         60.5 GB   {ids['boot_phys']}")
L.append("")
L.append(f"/dev/{ids['boot_cont']} (synthesized):")
L.append(f"   0:      APFS Container Scheme -                      +60.5 GB   {ids['boot_cont']}")
L.append(f"                                 Physical Store {ids['boot_phys']}")
L.append(f"   1:                APFS Volume Macintosh HD - Data         32.6 GB   {ids['data']}")
L.append(f"   2:                APFS Volume Preboot                     83.8 MB   {ids['preboot']}")
L.append(f"   3:                APFS Volume Recovery                   528.6 MB   {ids['recovery']}")
L.append(f"   4:                APFS Volume VM                           1.1 GB   {ids['vm']}")
L.append(f"   5:                APFS Volume Macintosh HD               11.3 GB   {ids['boot_vol']}")
L.append("")
if state == "old":
    # 0.2.0 false model: plain HFS external1TB partition, external
    # Catalina container, Ubuntu CS partition. Must STOP.
    L.append(f"/dev/{ids['ext_whole']} (external, physical):")
    L.append(f"   0:      GUID_partition_scheme                        *1.0 TB     {ids['ext_whole']}")
    L.append(f"   1:                        EFI EFI                     209.7 MB   {ids['ext_efi']}")
    L.append(f"   2:                  Apple_HFS external1TB            {gb(ext_pv_b)}   {ids['ext_pv']}")
    L.append(f"   3:                 Apple_APFS Container disk6         100.0 GB   disk2s3")
    L.append(f"   4:           Apple_CoreStorage Ubuntu                  49.9 GB   disk2s4")
    L.append("")
    L.append("/dev/disk6 (synthesized):")
    L.append("   0:      APFS Container Scheme -                     +100.0 GB   disk6")
    L.append("                                 Physical Store disk2s3")
    L.append("   1:                APFS Volume Catalina-External          20.0 GB   disk6s1")
    (dest/"list.txt").write_text("\n".join(L)+"\n")
else:
    L.append(f"/dev/{ids['ext_whole']} (external, physical):")
    L.append(f"   0:      GUID_partition_scheme                        *1.0 TB     {ids['ext_whole']}")
    L.append(f"   1:                        EFI EFI                     209.7 MB   {ids['ext_efi']}")
    L.append(f"   2:           Apple_CoreStorage external1TB            {gb(ext_pv_b)}   {ids['ext_pv']}")
    if post and state != "post2" and state != "wrong-order":
        L.append(f"   7:                 Apple_APFS Container {ids['mon_cont']}         {gb(mon_ceil_b)}   {ids['mon_phys']}")
        if inst:
            L.append(f"   8:                  Apple_HFS {inst_name}            {gb(inst_size_b)}   disk2s8")
    L.append(f"   6:                 Apple_Boot Boot OS X               134.2 MB   {ids['boot1']}")
    if post and state == "post2":
        L.append(f"   7:                 Apple_APFS Container {ids['mon_cont']}         100.0 GB   {ids['mon_phys']}")
    if state != "no-ubuntu":
        L.append(f"   3:           Apple_CoreStorage Ubuntu                 {gb(ub_pv_b)}   {ids['ub_pv']}")
    if post and state == "wrong-order":
        L.append(f"   7:                 Apple_APFS Container {ids['mon_cont']}         100.0 GB   {ids['mon_phys']}")
    L.append(f"   4:                 Apple_Boot Boot OS X               134.2 MB   {ids['boot2']}")
    L.append("")
    if post:
        L.append(f"/dev/{ids['mon_cont']} (synthesized):")
        L.append(f"   0:      APFS Container Scheme -                     +{gb(mon_ceil_b)}   {ids['mon_cont']}")
        L.append(f"                                 Physical Store {ids['mon_phys']}")
        L.append(f"   1:                APFS Volume Monterey                   1.0 GB   {ids['mon_vol']}")
        L.append("")
    if state != "no-ubuntu":
        L.append(f"/dev/{ids['ub_lv']} (external, virtual):")
        L.append(f"   0:                  Apple_HFS Ubuntu                 +{gb(ub_lv_b)}   {ids['ub_lv']}")
        L.append(f"                                 Logical Volume on {ids['ub_pv']}")
        L.append(f"                                 {U['ub_lv']}")
        L.append("                                 Unlocked Encrypted")
        L.append("")
    L.append(f"/dev/{ids['image']} (disk image):")
    L.append(f"   0:      GUID_partition_scheme                        +100.0 MB   {ids['image']}")
    L.append(f"   1:                  Apple_HFS GoogleUpdater           100.0 MB   {ids['image']}s1")
    L.append("")
    L.append(f"/dev/{ids['ext_lv']} (external, virtual):")
    L.append(f"   0:                  Apple_HFS external1TB            +{gb(ext_lv_b)}   {ids['ext_lv']}")
    L.append(f"                                 Logical Volume on {ids['ext_pv']}")
    L.append(f"                                 {U['ext_lv']}")
    L.append("                                 Unlocked Encrypted")
    if state == "dup-ext":
        L.append("")
        L.append("/dev/disk10 (external, virtual):")
        L.append("   0:                  Apple_HFS external1TB            +949.5 GB   disk10")
        L.append(f"                                 Logical Volume on {ids['ext_pv']}")
        L.append("                                 77777777-8888-9999-AAAA-BBBBBBBBBBBB")
        L.append("                                 Unlocked Encrypted")
    (dest/"list.txt").write_text("\n".join(L)+"\n")
# apfs list
A = []
A.append("APFS Containers (3 found)" if post else "APFS Containers (1 found)")
A.append("")
A.append(f"+-- Container {ids['boot_cont']} {U['vol']}")
A.append(f"    APFS Container Reference:     {ids['boot_cont']}")
A.append("    Size (Capacity Ceiling):      60456656896 B (60.5 GB)")
A.append("    Capacity In Use By Volumes:   47722622976 B (47.7 GB)")
A.append("    Capacity Not Allocated:       12734033920 B (12.7 GB)")
A.append(f"    +-< Physical Store {ids['boot_phys']} {U['ext_pv']}")
A.append(f"    |   APFS Physical Store Disk:   {ids['boot_phys']}")
for vid, name, mount in [(ids['data'],"Macintosh HD - Data","/System/Volumes/Data"),
                         (ids['preboot'],"Preboot",None),(ids['recovery'],"Recovery",None),
                         (ids['vm'],"VM","/private/var/vm"),(ids['boot_vol'],"Macintosh HD","/")]:
    A.append(f"    +-> Volume {vid} {U['ub_lv']}")
    A.append(f"    |   APFS Volume Disk (Role):   {vid} (No specific role)")
    A.append(f"    |   Name:                      {name} (Case-insensitive)")
    if mount: A.append(f"    |   Mount Point:               {mount}")
if state == "mon-internal":
    A.append(f"    +-> Volume {ids['boot_cont']}s6 {U['ub_lv']}")
    A.append(f"|       Name:                      Monterey (Case-insensitive)")
if post or state == "dup-mon":
    A.append("")
    A.append(f"+-- Container {ids['mon_cont']} {U['vol']}")
    A.append(f"    APFS Container Reference:     {ids['mon_cont']}")
    A.append(f"    Size (Capacity Ceiling):      {mon_ceil_b} B ({gb(mon_ceil_b)})")
    A.append(f"    Capacity Not Allocated:       {mon_free_b} B ({gb(mon_free_b)})")
    A.append(f"    +-< Physical Store {ids['mon_phys']} {U['ext_pv']}")
    A.append(f"    +-> Volume {ids['mon_vol']} {U['ub_lv']}")
    A.append("    |   Name:                      Monterey (Case-insensitive)")
    if state == "dup-mon":
        A.append(f"    +-> Volume {ids['mon_cont']}s2 {U['ub_lv']}")
        A.append("    |   Name:                      Monterey (Case-insensitive)")
(dest/"apfs.txt").write_text("\n".join(A)+"\n")
# coreStorage list
def stack(lvg, pv, lv, pv_disk, lv_disk, pv_b, lv_b, name, free_b=400000000, conv=("Complete","-none-")):
    return [f"+-- Logical Volume Group {lvg}",
            "    ====================================================",
            f"    Name:         {name}",
            "    Status:       Online",
            f"    Size:         {pv_b} B ({gb(pv_b)})",
            f"    Free Space:   {free_b} B ({gb(free_b)})",
            f"    +-< Physical Volume {pv}",
            "    |   ----------------------------------------------------",
            "    |   Index:    0",
            f"    |   Disk:     {pv_disk}",
            "    |   Status:   Online",
            f"    |   Size:     {pv_b} B ({gb(pv_b)})",
            "    +-> Logical Volume Family " + lvg,
            "        ----------------------------------------------------",
            "        Encryption Status:       Unlocked",
            "        Encryption Type:         AES-XTS",
            f"        Conversion Status:       {conv[0]}",
            f"        +-> Logical Volume {lv}",
            "            ----------------------------------------------------",
            f"            Disk:                  {lv_disk}",
            f"            LV Name:               {name}",
            f"            Volume Name:           {name}",
            f"            Size (Total):          {lv_b} B ({gb(lv_b)})",
            f"            Conversion Progress:   {conv[1]}",
            "            Content Hint:          Apple_HFS"]
C = ["CoreStorage logical volume groups (2 found)", ""]
C += stack(U['ext_lvg'], U['ext_pv'], U['ext_lv'], ids['ext_pv'], ids['ext_lv'], ext_pv_b, ext_lv_b, "external1TB", free_b=ext_lvg_free_b, conv=tuple(ext_conv))
C.append("")
if state != "no-ubuntu":
    C += stack(U['ub_lvg'], U['ub_pv'], U['ub_lv'], ids['ub_pv'], ids['ub_lv'], ub_pv_b, ub_lv_b, "Ubuntu")
(dest/"cs.txt").write_text("\n".join(C)+"\n")
# info files
def info(key, lines):
    (dest/"info"/(key.replace("/","_")+".txt")).write_text("\n".join(lines)+"\n")
info("/", [f"   Device Identifier:         {ids['boot_vol']}",
           f"   Part of Whole:             {ids['boot_cont']}",
           "   Device Location:           Internal",
           f"   APFS Container:            {ids['boot_cont']}",
           "   Volume Name:               Macintosh HD"])
info(tmp+"/external1TB",
     [f"   Device Identifier:         {ids['ext_lv']}",
      f"   Part of Whole:             {ids['ext_lv']}",
      "   Device Location:           External",
      "   File System Personality:   Journaled HFS+",
      "   Volume Name:               external1TB",
      f"   Volume UUID:               {U['vol']}",
      f"   Disk Size:                 {gb(ext_lv_b)} ({ext_lv_b} Bytes)",
      f"   Volume Free Space:         {gb(ext_free_b)} ({ext_free_b} Bytes)"])
for key, did, whole, size in [(ids['ext_pv'],ids['ext_pv'],ids['ext_whole'],ext_pv_b),
                              (ids['ub_pv'],ids['ub_pv'],ids['ext_whole'],ub_pv_b),
                              (ids['ub_lv'],ids['ub_lv'],ids['ub_lv'],ub_lv_b)]:
    info(key, [f"   Device Identifier:         {did}",
               f"   Part of Whole:             {whole}",
               "   Device Location:           External",
               f"   Disk Size:                 {gb(size)} ({size} Bytes)"])
info(ids['ext_efi'], [f"   Device Identifier:         {ids['ext_efi']}",
                      f"   Part of Whole:             {ids['ext_whole']}",
                      "   Device Location:           External",
                      "   Volume Name:               EFI",
                      "   Mount Point:               ",
                      "   Disk Size:                 209.7 MB (209715200 Bytes)"])
if inst:
    info("disk2s8", ["   Device Identifier:         disk2s8",
                     f"   Part of Whole:             {ids['ext_whole']}",
                     "   Device Location:           External",
                     f"   File System Personality:   {inst_fs}",
                     f"   Volume Name:               {inst_name}",
                     "   Mount Point:               " + tmp + "/volumes/" + inst_name,
                     f"   Disk Size:                 {gb(inst_size_b)} ({inst_size_b} Bytes)"])
    (dest/"installer-id").write_text("disk2s8\n")
if post:
    info(ids['mon_vol'], [f"   Device Identifier:         {ids['mon_vol']}",
                          f"   Part of Whole:             {ids['mon_cont']}",
                          "   Device Location:           External",
                          f"   APFS Container:            {ids['mon_cont']}",
                          "   Volume Name:               Monterey"])
(dest/"df-free-kb").write_text(str(ext_free_b//1024)+"\n")
PYEOF
}
# after-fixture: overlay post state into stubstate/after for resizeStack
fixture_after() { # $1 F_STATE for after
  mkdir -p "$TMP/stubstate/after"
  F_STATE="$1" fixture "$TMP/stubstate/after"
  rm -rf "$TMP/stubstate/after/info"
  mkdir -p "$TMP/stubstate/after/info"
  F_STATE="$1" fixture "$TMP/stubstate/after"
}

# Synthetic expanded-payload templates (0.2.7): the pkgutil stub
# copies these trees into the expansion folder phase B creates,
# mirroring Payload/Applications/Install macOS Monterey.app and
# Payload/Library/Application Support/Dortania/OpenCore-Patcher.app.
# Destination apps are NOT pre-placed; phase B must stage them.
b_fixtures() { # $1 installer app version, $2 OCLP app version
  mkdir -p "$TMP/external1TB/MontereyMigrationWork" \
    "$TMP/stubstate/templates/installer/Applications/Install macOS Monterey.app/Contents/Resources" \
    "$TMP/stubstate/templates/installer/Applications/Install macOS Monterey.app/Contents/SharedSupport" \
    "$TMP/stubstate/templates/oclp/Library/Application Support/Dortania/OpenCore-Patcher.app/Contents/MacOS"
  sparse "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg" 738123145
  sparse "$TMP/external1TB/MontereyMigrationWork/InstallAssistant.pkg" 12409187001
  printf 'stub-sharedsupport-placeholder\n' > "$TMP/stubstate/templates/installer/Applications/Install macOS Monterey.app/Contents/SharedSupport/SharedSupport.dmg"
  cat > "$TMP/stubstate/templates/installer/Applications/Install macOS Monterey.app/Contents/Resources/createinstallmedia" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB_STATE/media-called"
# Simulate createinstallmedia: erase+rename the installer
# partition volume to Install macOS Monterey with bootable
# content, updating its diskutil info fixture by identifier.
vp=$(cat "$STUB_STATE/volumes-path")
iid=$(cat "$STUB_STATE/installer-id" 2>/dev/null || echo disk2s8)
mkdir -p "$vp/Install macOS Monterey/Install macOS Monterey.app" \
  "$vp/Install macOS Monterey/System/Library/CoreServices"
printf 'stub-boot-efi\n' > "$vp/Install macOS Monterey/System/Library/CoreServices/boot.efi"
key=$(printf '%s' "$iid" | tr '/' '_')
if [ -f "$STUB_STATE/info/$key.txt" ]; then
  sed -e "s|^   Volume Name:.*|   Volume Name:               Install macOS Monterey|" \
      -e "s|^   Mount Point:.*|   Mount Point:               $vp/Install macOS Monterey|" \
      "$STUB_STATE/info/$key.txt" > "$STUB_STATE/info/$key.txt.new"
  mv "$STUB_STATE/info/$key.txt.new" "$STUB_STATE/info/$key.txt"
fi
echo "Install media now available"
EOF
  chmod +x "$TMP/stubstate/templates/installer/Applications/Install macOS Monterey.app/Contents/Resources/createinstallmedia"
  write_plist "$TMP/stubstate/templates/installer/Applications/Install macOS Monterey.app" "$1"
  write_plist "$TMP/stubstate/templates/oclp/Library/Application Support/Dortania/OpenCore-Patcher.app" "$2"
  cat > "$TMP/stubstate/templates/oclp/Library/Application Support/Dortania/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher" <<'EOF'
#!/bin/bash
echo "$0 $*" >> "$STUB_STATE/oclp-calls"
case "$1" in
  --build)
    mkdir -p Build-Folder/OpenCore-Build/EFI/OC
    _sbm="Disabled"; _csr="AwgAAA=="
    if [ "${STUB_OCLP_MODE:-good}" = "bad-config" ]; then
      _sbm="Default"; _csr="AAAAAA=="
    fi
    {
      printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n'
      printf '<key>Misc</key>\n<dict>\n<key>Security</key>\n<dict>\n'
      printf '<key>SecureBootModel</key>\n<string>%s</string>\n' "$_sbm"
      printf '</dict>\n</dict>\n<key>NVRAM</key>\n<dict>\n<key>Add</key>\n<dict>\n'
      printf '<key>7C436110-AB2A-4BBB-A880-FE41995C9F82</key>\n<dict>\n'
      printf '<key>csr-active-config</key>\n<data>\n%s\n</data>\n' "$_csr"
      printf '</dict>\n</dict>\n</dict>\n</dict>\n</plist>\n'
    } > Build-Folder/OpenCore-Build/EFI/OC/config.plist
    printf 'stub-opencore-efi\n' > Build-Folder/OpenCore-Build/EFI/OC/OpenCore.efi
    if [ "${STUB_OCLP_MODE:-good}" != "no-boot" ]; then
      mkdir -p Build-Folder/OpenCore-Build/System/Library/CoreServices
      printf 'stub-boot-efi\n' > Build-Folder/OpenCore-Build/System/Library/CoreServices/boot.efi
      printf 'stub-boot-efi\n' > Build-Folder/OpenCore-Build/boot.efi
    fi
    echo "Building OpenCore for $3" ;;
  --patch_sys_vol)
    case "${STUB_OCLP_MODE:-good}" in
      patch-fail)
        echo "- Starting Patch Process"
        echo "- Cannot continue with patching!!!"
        exit 0 ;;
      patch-incomplete)
        echo "- Starting Patch Process"
        echo "- Installing Patchset: Graphics: Intel Ivy Bridge"
        exit 0 ;;
      *)
        echo "- Starting Patch Process"
        echo "- Installing Patchset: Graphics: Intel Ivy Bridge"
        echo "- Patching complete"
        echo "Please reboot the machine for patches to take effect" ;;
    esac ;;
esac
exit 0
EOF
  chmod +x "$TMP/stubstate/templates/oclp/Library/Application Support/Dortania/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher"
  ln -sfn "$TMP/volumes" "$TMP/stubstate/volumes-link"
  printf '%s' "$TMP/volumes" > "$TMP/stubstate/volumes-path"
  mkdir -p "$TMP/volumes/MontereyInstaller" "$TMP/volumes/Install macOS Monterey"
}

# ---------- Phase S ----------
setup_case; F_STATE=pre fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command "no
"); RC=$?
check "S dry-run decline exits clean" "$([ $RC = 0 ] && contains 'Gate layout: PASS' && contains 'diskutil coreStorage resizeStack 33333333-4444-5555-6666-777777777777 22222222-3333-4444-5555-666666666666 849500000000B APFS Monterey 0b' && not_contains 'PARTITION SURGERY'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; F_STATE=post1 fixture_after post1
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S armed resizeStack order APFS-before-booter read-back PASS" "$([ $RC = 0 ] && contains 'Gate space-readback: PASS' && contains 'Phase S resolved' && grep -q 'coreStorage resizeStack' "$TMP/stubstate/resize-calls" && [ ! -f "$TMP/stubstate/plain-resize-calls" ] && [ ! -f "$TMP/state/space-phase.marker" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after post2
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S armed resizeStack order booter-before-APFS read-back PASS" "$([ $RC = 0 ] && contains 'Gate space-readback: PASS'; echo $?)"

setup_case; F_STATE=old fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S old false-model layout STOPs" "$([ $RC != 0 ] && contains 'STOP:' && not_contains 'PARTITION SURGERY'; echo $?)"

setup_case; F_STATE=old fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
check "A old false-model layout plain run-S-first STOP" "$([ $RC != 0 ] && contains 'Run phase S first'; echo $?)"

setup_case; F_STATE=dup-ext fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S duplicate external1TB LV STOPs" "$([ $RC != 0 ] && contains 'found 2 CoreStorage logical volume'; echo $?)"

setup_case; F_STATE=no-ubuntu fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S Ubuntu missing STOPs" "$([ $RC != 0 ] && contains 'STOP:' && not_contains 'PARTITION SURGERY'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; echo 100000000 > "$TMP/stubstate/df-free-kb"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S free below 150 GB STOPs" "$([ $RC != 0 ] && contains 'below the 150 GB required'; echo $?)"

setup_case; F_STATE=shrunk fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S already-shrunk without Monterey STOPs" "$([ $RC != 0 ] && contains 'already in the about 849.5 GB shrunk class'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_CONTAINER="disk99")
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S internal boot container mismatch STOPs" "$([ $RC != 0 ] && contains 'boot container mismatch'; echo $?)"

setup_case; F_STATE=renumbered fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_CONTAINER="disk4" MONTEREY_TEST_BOOT_WHOLE="disk4")
OUT=$(run_phase Phase-S-Space.command "no
"); RC=$?
check "S renumbered identifiers pass by substance" "$([ $RC = 0 ] && contains 'Gate layout: PASS' && contains 'external disk disk5'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; STUB_DRIFT=1
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S fingerprint drift before write STOPs" "$([ $RC != 0 ] && contains 'fingerprint drifted' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; STUB_DRIFT_FREE=1
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S free-space drop before write STOPs" "$([ $RC != 0 ] && contains 'free space fell' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; STUB_RESIZE_FAIL=1
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S resizeStack failure no-change marker removed" "$([ $RC != 0 ] && contains 'read-back proves nothing changed' && [ ! -f "$TMP/state/space-phase.marker" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after post1; STUB_RESIZE_FAIL=1
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S resizeStack failure with change is partial, marker left" "$([ $RC != 0 ] && contains 'cannot prove nothing changed' && [ -f "$TMP/state/space-phase.marker" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after post-ubuntu-changed
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S read-back Ubuntu size mismatch partial STOP" "$([ $RC != 0 ] && contains 'Read-back mismatch' && contains 'Ubuntu PV size' && [ -f "$TMP/state/space-phase.marker" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after wrong-order
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S read-back wrong partition order partial STOP" "$([ $RC != 0 ] && contains 'STOP' && [ -f "$TMP/state/space-phase.marker" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command ""); RC=$?
check "S already provisioned exits resolved, no shrink" "$([ $RC = 0 ] && contains 'Already provisioned' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=post-lowfree fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S provisioned below floor STOPs, no second shrink" "$([ $RC != 0 ] && contains 'will not shrink external1TB a second time'; echo $?)"

setup_case; F_STATE=dup-mon fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S duplicate Monterey volumes STOP" "$([ $RC != 0 ] && contains 'volumes named'; echo $?)"

setup_case; F_STATE=mon-internal fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S Monterey in internal container STOPs" "$([ $RC != 0 ] && contains 'internal Catalina container'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
echo "state=SPACE_PHASE_COMPLETED version=0.2.5" > "$TMP/state/state.txt"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S completed-state guard STOPs second shrink" "$([ $RC != 0 ] && contains 'Refusing a second shrink'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
touch "$TMP/state/space-phase.marker"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S marker guard STOPs second shrink" "$([ $RC != 0 ] && contains 'previous run stopped mid-surgery'; echo $?)"

# 0.2.5 conversion gate + completion fixtures. Rig evidence
# 2026-12-20 15:43 EST: resizeStack wedged 3h20 with conversion
# Converting (forward) 4%; reboot left LV shrunk, PV unshrunk,
# marker bound. Marker helper writes the bound partial marker.
write_partial_marker() {
  printf 'started fixture version=0.2.2 ext_lv=disk5 ext_lv_uuid=33333333-4444-5555-6666-777777777777 ext_pv=disk2s2 ext_pv_uuid=22222222-3333-4444-5555-666666666666 ext_vol_uuid=AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE ext_whole=disk2 orig_lv_bytes=949500000000 orig_pv_bytes=949900000000 planned_cmd_sha256=fixture planned_cmd=\"diskutil coreStorage resizeStack fixture\"\n' > "$TMP/state/space-phase.marker"
  echo "state=SPACE_PHASE_STARTED ext_lv=disk5 version=0.2.2" > "$TMP/state/state.txt"
}
setup_case; F_EXT_CONVERSION='Converting (forward)|4%' F_STATE=pre fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command ""); RC=$?
check "S conversion Converting 4% STOPs in dry run, no ARM offered" "$([ $RC != 0 ] && contains 'Gate conversion: STOP' && contains 'Converting (forward)' && contains 'progress 4%' && contains 'no override' && not_contains 'Type ARM to proceed' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"
setup_case; F_EXT_CONVERSION='Converting (forward)|96%' F_STATE=partial fixture "$TMP/stubstate"; write_partial_marker
OUT=$(run_phase Phase-S-Space.command ""); RC=$?
check "S partial + conversion incomplete STOPs, no completion ARM" "$([ $RC != 0 ] && contains 'Partial space state detected' && contains 'Gate conversion: STOP' && contains 'progress 96%' && not_contains 'Type ARM to proceed' && [ ! -f "$TMP/stubstate/resizepv-calls" ] && [ -f "$TMP/state/space-phase.marker" ]; echo $?)"
setup_case; F_STATE=partial fixture "$TMP/stubstate"; write_partial_marker
OUT=$(run_phase Phase-S-Space.command "no
"); RC=$?
check "S partial + conversion Complete dry-run decline shows exact resizePV" "$([ $RC = 0 ] && contains 'Gate conversion: PASS' && contains 'diskutil coreStorage resizePV 22222222-3333-4444-5555-666666666666 849900000000B APFS Monterey 0b' && contains 'Mechanism uncertainty' && not_contains 'PARTITION SURGERY' && [ -f "$TMP/state/space-phase.marker" ]; echo $?)"
setup_case; F_STATE=partial fixture "$TMP/stubstate"; fixture_after post1; write_partial_marker
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S partial completion armed resizePV read-back PASS, marker removed" "$([ $RC = 0 ] && contains 'Gate space-readback: PASS' && contains 'completion resizePV' && contains 'Phase S resolved' && grep -q 'coreStorage resizePV' "$TMP/stubstate/resizepv-calls" && [ ! -f "$TMP/stubstate/resize-calls" ] && [ ! -f "$TMP/state/space-phase.marker" ]; echo $?)"
setup_case; F_STATE=partial fixture "$TMP/stubstate"; write_partial_marker; STUB_RESIZE_FAIL=1
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S completion resizePV failure no-change, marker left" "$([ $RC != 0 ] && contains 'read-back proves nothing changed' && contains 'Marker and partial state left intact' && [ -f "$TMP/state/space-phase.marker" ]; echo $?)"
setup_case; F_STATE=partial fixture "$TMP/stubstate"; fixture_after post-ubuntu-changed; write_partial_marker
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S completion read-back Ubuntu mismatch partial STOP, marker left" "$([ $RC != 0 ] && contains 'Read-back mismatch after completion surgery' && contains 'Ubuntu PV size' && [ -f "$TMP/state/space-phase.marker" ]; echo $?)"
setup_case; F_STATE=partial fixture "$TMP/stubstate"; write_partial_marker
sed -i.bak 's/33333333-4444/33333333-9999/' "$TMP/state/space-phase.marker"
OUT=$(run_phase Phase-S-Space.command ""); RC=$?
check "S partial marker UUID mismatch STOPs, no completion" "$([ $RC != 0 ] && contains 'previous run stopped mid-surgery' && not_contains 'Planned completion command' && [ ! -f "$TMP/stubstate/resizepv-calls" ]; echo $?)"
setup_case; F_STATE=partial fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command ""); RC=$?
check "S partial sizes without marker STOPs shrunk class" "$([ $RC != 0 ] && contains 'already in the about 849.5 GB shrunk class' && [ ! -f "$TMP/stubstate/resizepv-calls" ]; echo $?)"
setup_case; F_STATE=pre fixture "$TMP/stubstate"; STUB_DRIFT_CONVERSION=1
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S conversion drift pre-ARM STOPs, no resize" "$([ $RC != 0 ] && contains 'Gate conversion: STOP' && contains 'pre-write fingerprint re-read' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"


# 0.2.2 writability fixtures: rig evidence 2026-12-20 13:44 EST
# (external1TB root permission-denied after ARM+OVERRIDE in
# 0.2.1). MONTEREY_TEST_UNWRITABLE simulates root ownership;
# off-machine tests run as root, where chmod would not deny.
setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after post1
mkdir -p "$TMP/external1TB/AcademyCatalinaUpgrade"
EXTRA+=(MONTEREY_TEST_UNWRITABLE="/external1TB")
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S unwritable volume root: state marker + Academy staging route, armed PASS" "$([ $RC = 0 ] && contains 'Gate state-writable: PASS' && contains 'AcademyCatalinaUpgrade folder and probed writable' && contains 'Gate marker: PASS' && contains 'Phase S resolved' && [ ! -f "$TMP/external1TB/.AcademyMontereySpace" ] && [ ! -f "$TMP/state/space-phase.marker" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after post1
EXTRA+=(MONTEREY_TEST_UNWRITABLE="/external1TB:/AcademyCatalinaUpgrade")
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S unwritable root+Academy, admin: sudo-create route disclosed pre-ARM, armed PASS" "$([ $RC = 0 ] && contains 'PASS-WITH-SUDO' && contains 'never the volume root' && contains 'Phase S resolved'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_UNWRITABLE="/external1TB:/AcademyCatalinaUpgrade" MONTEREY_TEST_ADMIN="no")
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S no writable staging route non-admin STOPs in dry run before ARM" "$([ $RC != 0 ] && contains 'No writable staging work-dir route' && contains 'before ARM' && not_contains 'Type ARM to proceed' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
touch "$TMP/external1TB/.AcademyMontereySpace"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S legacy root marker still guards second shrink" "$([ $RC != 0 ] && contains 'previous run stopped mid-surgery'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/AcademyCatalinaUpgrade"
EXTRA+=(MONTEREY_TEST_UNWRITABLE="/external1TB")
OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
check "A unwritable volume root selects Academy staging subdir in dry run" "$([ $RC = 0 ] && contains 'AcademyCatalinaUpgrade/MontereyMigrationWork' && contains 'Gate staging-space: PASS' && contains 'Gate state-writable: PASS'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_UNWRITABLE="/external1TB:/AcademyCatalinaUpgrade" MONTEREY_TEST_ADMIN="no")
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A no writable staging route non-admin STOPs before ARM" "$([ $RC != 0 ] && contains 'No writable staging work-dir route' && not_contains 'Type ARM to proceed'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"; touch "$TMP/external1TB/MontereyMigrationWork/owner-file.txt"
EXTRA+=(MONTEREY_TEST_UNWRITABLE="/external1TB:/MontereyMigrationWork")
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S pre-existing non-empty unwritable work dir: no recursive chown route, dry-run STOP" "$([ $RC != 0 ] && not_contains 'Type ARM to proceed' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"; touch "$TMP/external1TB/MontereyMigrationWork/owner-file.txt"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S owner file in staging work dir STOPs before surgery" "$([ $RC != 0 ] && contains 'not a MontereyMigration artifact' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"; touch "$TMP/external1TB/MontereyMigrationWork/.AcademyMontereyProbe.4242"
OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
check "A stale probe leftover does not strand staging" "$([ $RC = 0 ] && contains 'Gate staging-space: PASS'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"; touch "$TMP/external1TB/MontereyMigrationWork/owner-file.txt"
EXTRA+=(MONTEREY_TEST_UNWRITABLE="/external1TB:/MontereyMigrationWork" MONTEREY_TEST_UNREADABLE="/MontereyMigrationWork")
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S unreadable non-empty work dir is not treated as empty for sudo route" "$([ $RC != 0 ] && not_contains 'Type ARM to proceed' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after post1
mkdir -p "$TMP/external1TB/AcademyCatalinaUpgrade/MontereyMigrationWork"
EXTRA+=(MONTEREY_TEST_UNWRITABLE="/external1TB:/AcademyCatalinaUpgrade")
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S Academy subdir writable though parent unwritable selects Academy route" "$([ $RC = 0 ] && contains 'AcademyCatalinaUpgrade folder and probed writable' && contains 'Phase S resolved'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
mkdir -p "$TMP/elsewhere"; ln -s "$TMP/elsewhere" "$TMP/external1TB/MontereyMigrationWork"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S symlinked work dir is not a staging route" "$([ $RC != 0 ] && not_contains 'Type ARM to proceed' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"; ln -s "$TMP/backupvol" "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg"
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A symlink entry in work dir STOPs" "$([ $RC != 0 ] && contains 'contains symlink' && not_contains 'Type ARM to proceed'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork/Build-Folder"; touch "$TMP/external1TB/MontereyMigrationWork/Build-Folder/owner-file.txt"
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A owner file nested in Build-Folder STOPs" "$([ $RC != 0 ] && contains 'not the OpenCore build output'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
ln -s "$TMP/backupvol" "$TMP/external1TB/Applications"
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A symlinked Applications staging target STOPs" "$([ $RC != 0 ] && contains 'is a symlink' && not_contains 'Type ARM to proceed'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork/MontereyMigration.app/Contents/Resources"
ln -s "$TMP/backupvol" "$TMP/external1TB/MontereyMigrationWork/MontereyMigration.app/Contents/Resources/Phase-E-RootPatch.command"
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A staged app with symlinked phase E script STOPs" "$([ $RC != 0 ] && contains 'not this package'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
rm "$TMP/stubstate/tm-dest.txt" "$TMP/stubstate/tm-latest.txt"
OUT=$(run_phase Phase-S-Space.command "ARM
no
"); RC=$?
check "S no backup destination requires OVERRIDE" "$([ $RC != 0 ] && contains 'no Time Machine destination' && contains 'no OVERRIDE'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after post1
rm "$TMP/stubstate/tm-dest.txt" "$TMP/stubstate/tm-latest.txt"
OUT=$(run_phase Phase-S-Space.command "ARM
OVERRIDE
"); RC=$?
check "S OVERRIDE accepted and logged" "$([ $RC = 0 ] && contains 'Backup OVERRIDE accepted'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
printf '%s/Backups.backupdb/TestMac/2026-11-01-120000\n' "$TMP/backupvol" > "$TMP/stubstate/tm-latest.txt"
OUT=$(run_phase Phase-S-Space.command "no
"); RC=$?
check "S stale backup reported with age" "$([ $RC = 0 ] && contains 'days old, limit 7' && contains 'not claimed to cover'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
printf '====================================================\nName          : Ubuntu\nMount Point   : /Volumes/Ubuntu\nID            : BBBBBBBB-CCCC-DDDD-EEEE-FFFFFFFFFFFF\n' > "$TMP/stubstate/tm-dest.txt"
printf '/Volumes/Ubuntu/Backups.backupdb/TestMac/%s-162700\n' "$(date +%Y-%m-%d)" > "$TMP/stubstate/tm-latest.txt"
OUT=$(run_phase Phase-S-Space.command "no
"); RC=$?
check "S Ubuntu destination same-disk WARN, OVERRIDE required" "$([ $RC = 0 ] && contains 'Ubuntu at /Volumes/Ubuntu' && contains 'shares the disk being resized' && contains 'ARM will require a typed OVERRIDE'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
OUT=$(run_phase Phase-S-Space.command " ARM
"); RC=$?
check "S whitespace-padded ARM is not ARM" "$([ $RC = 0 ] && contains 'Not armed' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
printf '====================================================\nName          : external1TB\nKind          : Local\nMount Point   : /Volumes/external1TB\nID            : A837391C-5804-4F81-87BA-B876EB296304\n' > "$TMP/stubstate/tm-dest.txt"
printf '/Volumes/external1TB/Backups.backupdb/TestMac/%s-120000\n' "$(date +%Y-%m-%d)" > "$TMP/stubstate/tm-latest.txt"
OUT=$(run_phase Phase-S-Space.command "ARM
"); RC=$?
check "S recent backup on external1TB itself WARNs, OVERRIDE required" "$([ $RC != 0 ] && contains 'shares the disk being resized' && contains 'no OVERRIDE was typed' && [ ! -f "$TMP/stubstate/resize-calls" ]; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"; fixture_after post1
printf '====================================================\nName          : external1TB\nKind          : Local\nMount Point   : /Volumes/external1TB\nID            : A837391C-5804-4F81-87BA-B876EB296304\n' > "$TMP/stubstate/tm-dest.txt"
printf '/Volumes/external1TB/Backups.backupdb/TestMac/%s-120000\n' "$(date +%Y-%m-%d)" > "$TMP/stubstate/tm-latest.txt"
OUT=$(run_phase Phase-S-Space.command "ARM
OVERRIDE
"); RC=$?
check "S same-disk backup OVERRIDE accepted and logged" "$([ $RC = 0 ] && contains 'Backup OVERRIDE accepted' && contains 'Phase S resolved'; echo $?)"

# ---------- Phase A ----------
setup_case; F_STATE=pre fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A before provisioned plain run-S-first STOP" "$([ $RC != 0 ] && contains 'Monterey is not provisioned yet. Run phase S first'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
check "A provisioned dry-run staging on external1TB" "$([ $RC = 0 ] && contains 'Gate staging-space: PASS' && contains 'Staging route: external1TB' && contains 'Gate free-space: PASS'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"
sparse "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg" 738123145
sparse "$TMP/external1TB/MontereyMigrationWork/InstallAssistant.pkg" 12409187001
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A armed verifies pre-seeded pinned artifacts" "$([ $RC = 0 ] && contains 'Phase A resolved'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"
sparse "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg" 738123145
sparse "$TMP/external1TB/MontereyMigrationWork/InstallAssistant.pkg" 12409187001
STUB_HASH=bad
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A pin hash mismatch STOPs" "$([ $RC != 0 ] && contains 'refusing a mismatched artifact'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"
sparse "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg" 738123145
sparse "$TMP/external1TB/MontereyMigrationWork/InstallAssistant.pkg" 12409187001
STUB_SIGNER=bad
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A signer mismatch STOPs" "$([ $RC != 0 ] && contains 'signer does not match'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"
sparse "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg" 738123145
sparse "$TMP/external1TB/MontereyMigrationWork/InstallAssistant.pkg" 12409187001
STUB_SPCTL=bad
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A spctl rejected STOPs (0.2.5 regression)" "$([ $RC != 0 ] && contains 'notarization unverifiable'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; echo 10000000 > "$TMP/stubstate/df-free-kb"
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A staging insufficient STOPs with figures" "$([ $RC != 0 ] && contains 'Staging space insufficient'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"; touch "$TMP/external1TB/MontereyMigrationWork/owner-file.txt"
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A owner file in work dir STOPs" "$([ $RC != 0 ] && contains 'not a MontereyMigration artifact'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_MODEL="MacBookPro9,2")
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A wrong model STOPs" "$([ $RC != 0 ] && contains 'built only for MacBookAir5,2'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_AC="no")
OUT=$(run_phase Phase-A-Fetch-Verify.command "ARM
"); RC=$?
check "A not on AC STOPs" "$([ $RC != 0 ] && contains 'Not on AC power'; echo $?)"

# ---------- Phase B ----------
setup_case; F_STATE=pre fixture "$TMP/stubstate"
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
"); RC=$?
check "B before provisioned plain run-S-first STOP" "$([ $RC != 0 ] && contains 'Run phase S first'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
OUT=$(run_phase Phase-B-Installer-Media.command "no
"); RC=$?
check "B dry-run decline states carve plan, no removable device" "$([ $RC = 0 ] && contains 'OpenCore will be built by the OCLP command line' && contains 'Gate installer-partition: PLAN' && contains 'diskutil apfs resizeContainer disk2s7 80g JHFS+ MontereyInstaller 0' && contains 'no removable device is used' && not_contains 'Type the exact whole-disk'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; fixture_after post-inst; b_fixtures 17.7.61 2.5.1
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B armed carve+media full CLI route PASS" "$([ $RC = 0 ] && contains 'Gate config-semantics: PASS' && contains 'Gate EFI-install: PASS' && contains 'boot path System/Library/CoreServices/boot.efi' && contains 'Gate installer-carve: PASS' && contains 'Gate installer-media: PASS' && contains 'Phase B resolved' && contains 'Gate expanded-bundle: PASS' && contains 'Gate installer-app: PASS (destination' && contains 'Gate OCLP-app: PASS (destination' && contains 'Gate staged-placement: PASS' && grep -q -- '--build --model MacBookAir5,2 --disable_sip --disable_smb' "$TMP/stubstate/oclp-calls" && grep -q 'apfs resizeContainer disk2s7 80g JHFS+ MontereyInstaller 0' "$TMP/stubstate/resizecontainer-calls" && [ -f "$TMP/volumes/EFI/EFI/OC/config.plist" ] && [ -f "$TMP/external1TB/MontereyMigrationWork/MontereyMigration.app/Contents/Resources/Phase-E-RootPatch.command" ] && [ ! -f "$TMP/stubstate/addvolume-calls" ] && [ ! -f "$TMP/stubstate/erase-calls" ] && [ ! -f "$TMP/stubstate/installer-calls" ] && [ "$(grep -c -- '--expand-full' "$TMP/stubstate/pkgutil-expand-calls")" = 2 ] && [ -x "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/Resources/createinstallmedia" ] && [ -x "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher" ] && [ ! -e "$TMP/external1TB/MontereyMigrationWork/.expand-InstallAssistant" ] && [ ! -e "$TMP/external1TB/MontereyMigrationWork/.expand-OpenCore-Patcher" ]; echo $?)"

setup_case; F_STATE=post-inst fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B prior-run installer partition reused, no second carve" "$([ $RC = 0 ] && contains 'Gate installer-partition: PASS' && contains 'Gate installer-fingerprint: PASS' && contains 'Phase B resolved' && [ ! -f "$TMP/stubstate/resizecontainer-calls" ]; echo $?)"

setup_case; F_STATE=post-inst-media fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
Install macOS Monterey
"); RC=$?
check "B media-named partition reused and re-erased only" "$([ $RC = 0 ] && contains 'Phase B resolved' && [ ! -f "$TMP/stubstate/resizecontainer-calls" ]; echo $?)"

setup_case; F_STATE=post-inst-badfs fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
"); RC=$?
check "B APFS installer partition refused pre-ARM" "$([ $RC != 0 ] && contains 'not Journaled HFS+' && not_contains 'Type ARM to proceed' && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post-inst-small fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
"); RC=$?
check "B undersized installer partition refused pre-ARM" "$([ $RC != 0 ] && contains 'outside the 16-24 GB class' && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.0.0 2.5.1
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B wrong installer app version STOPs before media" "$([ $RC != 0 ] && contains 'unpinned installer' && contains 'STOP before placement' && [ ! -e "$TMP/external1TB/Applications/Install macOS Monterey.app" ] && [ ! -f "$TMP/stubstate/media-called" ] && [ ! -f "$TMP/stubstate/resizecontainer-calls" ] && [ ! -f "$TMP/stubstate/installer-calls" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.4.0
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B wrong OCLP app version STOPs before media" "$([ $RC != 0 ] && contains 'unpinned OCLP app' && contains 'STOP before placement' && [ -e "$TMP/external1TB/Applications/Install macOS Monterey.app" ] && [ ! -e "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app" ] && [ ! -f "$TMP/stubstate/media-called" ] && [ ! -f "$TMP/stubstate/installer-calls" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
 MontereyInstaller
"); RC=$?
check "B whitespace partition confirmation refused" "$([ $RC != 0 ] && contains 'confirmation did not match' && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_OCLP_MODE=bad-config
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B bad config semantics STOP before EFI copy" "$([ $RC != 0 ] && contains 'SecureBootModel is' && contains 'not Disabled' && [ ! -f "$TMP/volumes/EFI/EFI/OC/config.plist" ] && [ ! -f "$TMP/stubstate/media-called" ] && grep -q -- '--disable_sip --disable_smb' "$TMP/stubstate/oclp-calls"; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_OCLP_MODE=no-boot
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B build without boot path STOP before EFI copy" "$([ $RC != 0 ] && contains 'no boot path' && [ ! -f "$TMP/volumes/EFI/EFI/OC/config.plist" ] && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
mkdir -p "$TMP/volumes/EFI/EFI/OC-previous-1" "$TMP/volumes/EFI/EFI/OC-previous-2" \
  "$TMP/volumes/EFI/System-previous-1" "$TMP/volumes/EFI/EFI/BOOT-previous-1"
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B move-aside accumulation bound STOP" "$([ $RC != 0 ] && contains 'moved-aside previous payloads' && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

# ---------- Phase B script-free staging (0.2.7) ----------
setup_case; F_STATE=post-inst fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
mkdir -p "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents" \
  "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app/Contents"
write_plist "$TMP/external1TB/Applications/Install macOS Monterey.app" 17.0.0
write_plist "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app" 2.4.0
echo prior-installer > "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/prior-marker"
echo prior-oclp > "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app/Contents/prior-marker"
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B pre-existing apps moved aside dated, never merged/deleted" "$([ $RC = 0 ] && contains 'moving it aside to' && contains 'prior app retained at' && contains 'Phase B resolved' && ls "$TMP/external1TB/Applications/"Install\ macOS\ Monterey.app.previous-*/Contents/prior-marker >/dev/null 2>&1 && ls "$TMP/external1TB/Library/Application Support/Dortania/"OpenCore-Patcher.app.previous-*/Contents/prior-marker >/dev/null 2>&1 && grep -q '<string>17.7.61</string>' "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/Info.plist" && grep -q '<string>2.5.1</string>' "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app/Contents/Info.plist" && [ ! -e "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/prior-marker" ] && [ ! -f "$TMP/stubstate/installer-calls" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_EXPAND_DEFECT=dup
mkdir -p "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents"
write_plist "$TMP/external1TB/Applications/Install macOS Monterey.app" 17.0.0
echo prior-installer > "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/prior-marker"
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B duplicate installer bundle in payload STOPs, prior app intact" "$([ $RC != 0 ] && contains 'holds 2 folders named' && contains 'expected exactly 1' && [ -f "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/prior-marker" ] && ! ls "$TMP/external1TB/Applications/"Install\ macOS\ Monterey.app.previous-* >/dev/null 2>&1 && [ ! -f "$TMP/stubstate/media-called" ] && [ ! -f "$TMP/stubstate/resizecontainer-calls" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_EXPAND_DEFECT=missing
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B missing installer bundle in payload STOPs" "$([ $RC != 0 ] && contains 'holds 0 folders named' && [ ! -e "$TMP/external1TB/Applications/Install macOS Monterey.app" ] && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_EXPAND_DEFECT=no-cim
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B missing createinstallmedia STOPs before placement" "$([ $RC != 0 ] && contains 'createinstallmedia is missing' && contains 'STOP before placement' && [ ! -e "$TMP/external1TB/Applications/Install macOS Monterey.app" ] && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_EXPAND_DEFECT=no-shared
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B missing SharedSupport.dmg STOPs before placement" "$([ $RC != 0 ] && contains 'SharedSupport.dmg is missing' && contains 'STOP before placement' && [ ! -e "$TMP/external1TB/Applications/Install macOS Monterey.app" ] && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_SHARED_BYTES=1000000000
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B undersized SharedSupport.dmg STOPs with numbers" "$([ $RC != 0 ] && contains 'SharedSupport.dmg (installer app staged) is 1000000000 bytes, below the 8000000000-byte floor' && [ ! -e "$TMP/external1TB/Applications/Install macOS Monterey.app" ] && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_EXPAND_DEFECT=dup-oclp
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B duplicate OCLP bundle in payload STOPs before media" "$([ $RC != 0 ] && contains 'holds 2 folders named' && [ ! -e "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app" ] && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_EXPAND_DEFECT=expand-fail
mkdir -p "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents"
echo prior-installer > "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/prior-marker"
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B expansion failure STOPs, prior app intact, no media" "$([ $RC != 0 ] && contains 'package expansion failed' && [ -f "$TMP/external1TB/Applications/Install macOS Monterey.app/Contents/prior-marker" ] && [ ! -f "$TMP/stubstate/media-called" ] && [ ! -f "$TMP/stubstate/resizecontainer-calls" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; STUB_CODESIGN=bad
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B codesign rejection STOPs before placement" "$([ $RC != 0 ] && contains 'codesign verification against the Apple anchor FAILED' && contains 'STOP before placement' && [ ! -e "$TMP/external1TB/Applications/Install macOS Monterey.app" ] && [ ! -f "$TMP/stubstate/media-called" ]; echo $?)"

setup_case; F_STATE=post-inst fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1
mkdir -p "$TMP/external1TB/MontereyMigrationWork/.expand-InstallAssistant/leftover"
echo leftover > "$TMP/external1TB/MontereyMigrationWork/.expand-InstallAssistant/leftover/junk"
OUT=$(run_phase Phase-B-Installer-Media.command "ARM
MontereyInstaller
"); RC=$?
check "B leftover expansion folder removed/recreated, PASS" "$([ $RC = 0 ] && contains 'reclaimable from prior expansion folders' && contains 'Phase B resolved' && [ ! -e "$TMP/external1TB/MontereyMigrationWork/.expand-InstallAssistant" ]; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"
cp -R "$BASE/monterey-migration/MontereyMigration.app" "$TMP/external1TB/MontereyMigrationWork/MontereyMigration.app"
sed -i.bak 's/0\.2\.7/0.2.6/g' "$TMP/external1TB/MontereyMigrationWork/MontereyMigration.app/Contents/Info.plist"
rm -f "$TMP/external1TB/MontereyMigrationWork/MontereyMigration.app/Contents/Info.plist.bak"
OUT=$(run_phase Phase-A-Fetch-Verify.command "no
"); RC=$?
check "A prior-version staged MontereyMigration.app does not strand upgrade" "$([ $RC = 0 ] && contains 'Gate staging-space: PASS'; echo $?)"


# ---------- Phase E ----------
e_fixtures() {
  mkdir -p "$TMP/external1TB/MontereyMigrationWork" "$TMP/sysapp/OpenCore-Patcher.app/Contents/MacOS"
  sparse "$TMP/external1TB/MontereyMigrationWork/OpenCore-Patcher.pkg" 738123145
  write_plist "$TMP/sysapp/OpenCore-Patcher.app" 2.5.1
  cp "$TMP/stubstate/templates/oclp/Library/Application Support/Dortania/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher" \
     "$TMP/sysapp/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher" 2>/dev/null || {
    printf '#!/bin/bash\necho "$*" >> "$STUB_STATE/oclp-calls"\necho patched\n' > "$TMP/sysapp/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher"
    chmod +x "$TMP/sysapp/OpenCore-Patcher.app/Contents/MacOS/OpenCore-Patcher"; }
  printf '#!/bin/bash\nexit 0\n' > "$TMP/helper"; chmod +x "$TMP/helper"
  EXTRA+=(MONTEREY_TEST_OS_VERSION="12.7.6" MONTEREY_TEST_OS_BUILD="21H1320"
    MONTEREY_TEST_OCLP_SYS_APP="$TMP/sysapp/OpenCore-Patcher.app"
    MONTEREY_TEST_HELPER="$TMP/helper"
    MONTEREY_TEST_CSR="System Integrity Protection status: disabled.")
}
setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; e_fixtures
EXTRA+=(MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000
Metal Support: Metal 2")
OUT=$(run_phase Phase-E-RootPatch.command ""); RC=$?
check "E already patched PASS, nothing done" "$([ $RC = 0 ] && contains 'already active'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; e_fixtures
EXTRA+=(MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000")
OUT=$(run_phase Phase-E-RootPatch.command "ARM
no
"); RC=$?
check "E armed root patch by command line PASS" "$([ $RC = 0 ] && contains 'Phase E patch run completed' && grep -q -- '--patch_sys_vol' "$TMP/stubstate/oclp-calls"; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; e_fixtures
EXTRA+=(MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000"
  MONTEREY_TEST_CSR="System Integrity Protection status: enabled.")
OUT=$(run_phase Phase-E-RootPatch.command "ARM
"); RC=$?
check "E SIP fully enabled STOPs (not booted via OpenCore)" "$([ $RC != 0 ] && contains 'SIP reports fully enabled'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; e_fixtures
EXTRA+=(MONTEREY_TEST_OS_VERSION="10.15.8" MONTEREY_TEST_DISPLAY="Intel HD Graphics 4000")
OUT=$(run_phase Phase-E-RootPatch.command "ARM
"); RC=$?
check "E on Catalina STOPs" "$([ $RC != 0 ] && contains 'runs only booted into Monterey'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; e_fixtures; STUB_OCLP_MODE=patch-fail
EXTRA+=(MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000")
OUT=$(run_phase Phase-E-RootPatch.command "ARM
"); RC=$?
check "E exit-0 Cannot-continue STOP, not recorded patched" "$([ $RC != 0 ] && contains 'patching is unproven' && contains 'PHASE_E_PATCHED was not recorded' && ! grep -q 'state=PHASE_E_PATCHED' "$TMP/state/state.txt"; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"; b_fixtures 17.7.61 2.5.1; e_fixtures; STUB_OCLP_MODE=patch-incomplete
EXTRA+=(MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000")
OUT=$(run_phase Phase-E-RootPatch.command "ARM
"); RC=$?
check "E exit-0 incomplete output STOP, not recorded patched" "$([ $RC != 0 ] && contains 'Patching complete' && ! grep -q 'state=PHASE_E_PATCHED' "$TMP/state/state.txt"; echo $?)"

# ---------- Phase D ----------
setup_case; F_STATE=post1 fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_OS_VERSION="12.7.6" MONTEREY_TEST_OS_BUILD="21H1320"
  MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000
Metal Support: Metal 2"
  MONTEREY_TEST_CSR="System Integrity Protection status: disabled."
  MONTEREY_TEST_WIFI="Status: Connected" MONTEREY_TEST_BLUETOOTH="Bluetooth Controller"
  MONTEREY_TEST_AUDIO="Built-in Output")
OUT=$(run_phase Phase-D-Verify.command ""); RC=$?
check "D pass on patched Monterey, cleanup gate printed" "$([ $RC = 0 ] && contains 'Phase D verdict: PASS' && contains 'Installer partition cleanup gate' && contains 'eraseVolume free none'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_OS_VERSION="12.7.6" MONTEREY_TEST_OS_BUILD="21H1320"
  MONTEREY_TEST_DISPLAY="Chipset Model: Intel HD Graphics 4000"
  MONTEREY_TEST_CSR="System Integrity Protection status: disabled."
  MONTEREY_TEST_WIFI="Status: Connected" MONTEREY_TEST_BLUETOOTH="Bluetooth"
  MONTEREY_TEST_AUDIO="Built-in")
OUT=$(run_phase Phase-D-Verify.command ""); RC=$?
check "D fail without Metal, phase E named" "$([ $RC != 0 ] && contains 'FAIL: graphics' && contains 'phase E'; echo $?)"

setup_case; F_STATE=post1 fixture "$TMP/stubstate"
EXTRA+=(MONTEREY_TEST_DISPLAY="Intel HD Graphics 4000 Metal"
  MONTEREY_TEST_CSR="disabled" MONTEREY_TEST_WIFI="Status: Connected"
  MONTEREY_TEST_BLUETOOTH="Bluetooth" MONTEREY_TEST_AUDIO="Built-in")
OUT=$(run_phase Phase-D-Verify.command ""); RC=$?
check "D fail on Catalina" "$([ $RC != 0 ] && contains 'FAIL: os-version'; echo $?)"

# ---------- Menu + hooks ----------
setup_case; F_STATE=pre fixture "$TMP/stubstate"
OUT=$(run_phase MontereyMigration.command " E
"); RC=$?
check "Menu whitespace choice runs nothing" "$([ $RC = 0 ] && contains 'No phase chosen'; echo $?)"

setup_case; F_STATE=pre fixture "$TMP/stubstate"
rm "$TMP/home/.academy-monterey-migration-test-mode"
EXTRA+=(MONTEREY_TEST_MODEL="FakeModel9,9")
OUT=$(run_phase Phase-S-Space.command "no
"); RC=$?
check "Test hooks inert without marker" "$(not_contains 'FakeModel9,9'; echo $?)"

# ---------- Static ----------
OUT=""; RC=0
for f in "$RES"/*.command "$RES"/lib/*.sh; do bash -n "$f" || RC=1; done
check "bash -n clean on all shipped scripts" "$RC"

OUT=$(grep -rn '(0\.2\.0\|version 0\.2\.0\|Version 0\.2\.0 adds\|MM_VERSION="0.2.0"' "$BASE/monterey-migration" || true)
check "no 0.2.0 version claim in shipped tree (historical retraction allowed)" "$([ -z "$OUT" ]; echo $?)"

OUT=$(grep -rn -i 'Catalina-External\|legacy route\|High Sierra' "$BASE/monterey-migration" || true)
check "no false-model claims in shipped tree" "$([ -z "$OUT" ]; echo $?)"

OUT=$(grep -rn 'e4b65f633f97818b26135ba19e528e59dd100a986cf11bdcde62ef51f1e1603a' "$RES/lib/common.sh" "$BASE/monterey-migration/PIN.md" | wc -l)
check "OCLP pin present in code and PIN" "$([ "$OUT" -ge 2 ]; echo $?)"

OUT=$(grep -rn 'c6c739887291bb4ac38f62e98a783ea078c7a529' "$RES/lib/common.sh" "$BASE/monterey-migration/PIN.md" | wc -l)
check "InstallAssistant pin present in code and PIN" "$([ "$OUT" -ge 2 ]; echo $?)"

OUT=$(grep -rn 'diskutil resizeVolume\|addVolume' "$RES" --include='*.command' --include='*.sh' | grep -v 'never\|no addVolume\|not run\|Plain diskutil\|is not used' || true)
check "no plain resizeVolume or addVolume surgery in shipped code" "$([ -z "$OUT" ]; echo $?)"

OUT=$(bash -c '. "$1"; mm_list_records "$(printf "/dev/disk1 (synthesized):\n   0:      APFS Container Scheme -                      +60.5 GB   disk1\n")"' _ "$RES/lib/space.sh")
check "synthesized header classified synthesized" "$(contains 'H|disk1|synthesized|synthesized'; echo $?)"

OUT=$(bash -c '. "$1"; mm_apfs_records "$(printf "+-- Container disk1 UUID\n    +-> Volume disk1s1 UUID\n    |   Name:                      Macintosh HD (Case-insensitive)\n    +-> Snapshot disk1s1s1 UUID\n    |   Name:                      Monterey (Case-insensitive)\n")"' _ "$RES/lib/space.sh")
check "APFS snapshot node resets current volume" "$([ $(printf '%s' "$OUT" | grep -c '^VOLUME|') = 1 ] && contains 'Macintosh HD'; echo $?)"

OUT=$(grep -rn -- '--disable_sip --disable_smb' "$RES/Phase-B-Installer-Media.command" | wc -l)
check "phase B build passes both disable flags" "$([ "$OUT" -ge 2 ]; echo $?)"

OUT=$(grep -rn -i 'right-click' "$BASE/monterey-migration" || true)
check "no right-click GUI step in shipped tree" "$([ -z "$OUT" ]; echo $?)"

OUT=$(grep -rn 'installer -target' "$RES/Phase-B-Installer-Media.command" "$RES/lib/common.sh" "$RES/lib/space.sh" || true)
check "no package-script staging in phase B code (0.2.7)" "$([ -z "$OUT" ]; echo $?)"

OUT=$(grep -rn 'pkgutil --expand-full' "$RES/lib/common.sh" | wc -l)
check "script-free expand-full staging present in code (0.2.7)" "$([ "$OUT" -ge 1 ]; echo $?)"

OUT=$(grep -rn -i 'usb' "$BASE/monterey-migration" --exclude=MontereyMigration || true)
check "no removable-device requirement in shipped tree (0.2.7)" "$([ -z "$OUT" ]; echo $?)"

if [ -f "$BASE/MontereyMigration-0.2.7.zip" ]; then
  OUT=$(python3 - "$BASE/MontereyMigration-0.2.7.zip" <<'PYEOF'
import sys, zipfile
names = zipfile.ZipFile(sys.argv[1]).namelist()
need = ["Phase-S-Space.command","Phase-A-Fetch-Verify.command","Phase-B-Installer-Media.command",
        "Phase-E-RootPatch.command","Phase-D-Verify.command","MontereyMigration.command",
        "lib/common.sh","lib/space.sh","Info.plist","README.md","PIN.md","PHASE-C.md"]
missing = [n for n in need if not any(x.endswith(n) for x in names)]
pkgs = [n for n in names if n.endswith(".pkg")]
print("missing", missing, "pkgs", pkgs, "entries", len(names))
PYEOF
)
  check "zip layout complete, no pkg" "$(contains 'missing [] pkgs []'; echo $?)"
else
  echo "SKIP: zip not built yet"
fi

# 0.2.2 verifier-5 fixtures
setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"
ln -s /nonexistent-target "$TMP/external1TB/MontereyMigrationWork/Build-Folder"
OUT=$(run_phase Phase-A-Fetch-Verify.command ""); RC=$?
check "A content gate STOPs on dangling symlink entry" "$([ $RC != 0 ] && contains "contains symlink 'Build-Folder'"; echo $?)"
setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork"
echo owner > "$TMP/external1TB/MontereyMigrationWork/..owner-hidden"
OUT=$(run_phase Phase-A-Fetch-Verify.command ""); RC=$?
check "A content gate STOPs on ..hidden entry" "$([ $RC != 0 ] && contains "contains '..owner-hidden'"; echo $?)"
setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork" "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app" "$TMP/external1TB/Applications"
ln -s "$TMP/external1TB/Library/Application Support/Dortania/OpenCore-Patcher.app" "$TMP/external1TB/Applications/OpenCore-Patcher.app"
OUT=$(run_phase Phase-A-Fetch-Verify.command ""); RC=$?
check "A re-run passes with OCLP Applications alias present" "$([ $RC = 0 ] && contains 'Gate staging-space: PASS'; echo $?)"
setup_case; F_STATE=post1 fixture "$TMP/stubstate"
mkdir -p "$TMP/external1TB/MontereyMigrationWork" "$TMP/external1TB/AcademyCatalinaUpgrade"
echo owner > "$TMP/external1TB/MontereyMigrationWork/owner.txt"
OUT=$(run_phase Phase-A-Fetch-Verify.command ""); RC=$?
check "content-invalid cand1 falls back to Academy route" "$([ $RC = 0 ] && contains 'AcademyCatalinaUpgrade/MontereyMigrationWork'; echo $?)"

# ---------- Identity + mapping (0.2.7, AGENTS.md identity gate) ----------
# Assertions run against the assembled zip bytes, not the source tree.
if [ -f "$BASE/MontereyMigration-0.2.7.zip" ]; then
  OUT=$(python3 - "$BASE/MontereyMigration-0.2.7.zip" <<'PYEOF'
import plistlib, struct, sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
names = z.namelist()
info = {i.filename: i for i in z.infolist()}
def ok(label, cond):
    print(("OK " if cond else "BAD ") + label)
roots = sorted({n.split("/")[0] for n in names})
ok("single bundle root MontereyMigration.app", roots == ["MontereyMigration.app"])
pl = plistlib.loads(z.read("MontereyMigration.app/Contents/Info.plist"))
ok("CFBundleVersion 0.2.7", pl.get("CFBundleVersion") == "0.2.7")
ok("CFBundleShortVersionString 0.2.7", pl.get("CFBundleShortVersionString") == "0.2.7")
ok("both version strings equal catalogue 0.2.7",
   pl.get("CFBundleVersion") == pl.get("CFBundleShortVersionString") == "0.2.7")
ok("Name=Display=macOS Monterey Migration",
   pl.get("CFBundleName") == pl.get("CFBundleDisplayName") == "macOS Monterey Migration")
ok("bundleId mapping", pl.get("CFBundleIdentifier") ==
   "com.detroitautomationacademy.monterey-migration")
ok("executable name mapping", pl.get("CFBundleExecutable") == "MontereyMigration")
ok("GetInfo product identity 0.2.7",
   "macOS Monterey Migration 0.2.7" in pl.get("CFBundleGetInfoString", ""))
ok("floor 10.15.0", pl.get("LSMinimumSystemVersion") == "10.15.0")
ok("no runtime version in identity keys",
   not any("17.0" in str(v) or "Terminal" in str(v) or "bash" in str(v)
           for v in pl.values() if isinstance(v, str)))
exe_name = "MontereyMigration.app/Contents/MacOS/MontereyMigration"
exe = z.read(exe_name)
ok("launcher not a script", not exe.startswith(b"#!"))
magic, cputype = struct.unpack("<II", exe[:8])
ok("launcher Mach-O 64 x86_64", magic == 0xFEEDFACF and cputype == 0x01000007)
ncmds = struct.unpack("<I", exe[16:20])[0]
off, minos, loads, signed = 32, None, [], False
for _ in range(ncmds):
    cmd, size = struct.unpack("<II", exe[off:off+8])
    if cmd == 0x32:  # LC_BUILD_VERSION
        platform, minos_v = struct.unpack("<II", exe[off+8:off+16])
        minos = (platform, minos_v >> 16, (minos_v >> 8) & 0xFF, minos_v & 0xFF)
    if cmd == 0x0C:  # LC_LOAD_DYLIB
        loads.append(exe[off+24:off+size].split(b"\0")[0].decode())
    if cmd == 0x1D:  # LC_CODE_SIGNATURE
        signed = True
    off += size
ok("launcher minos macOS <=10.15", minos is not None and minos[0] == 1
   and minos[1:] <= (10, 15, 0))
ok("launcher loads only libSystem", loads == ["/usr/lib/libSystem.B.dylib"])
ok("launcher ad-hoc signed", signed)
ok("launcher opens Terminal with menu command",
   b"/usr/bin/open" in exe and b"Terminal" in exe
   and b"/Contents/Resources/MontereyMigration.command" in exe)
ok("launcher carries no bash identity", b"/bin/bash" not in exe and b"#!/bin" not in exe)
ok("launcher version ident 0.2.7", b"MontereyMigration 0.2.7" in exe)
mode = info[exe_name].external_attr >> 16
ok("launcher exec bits in zip", mode & 0o111 == 0o111)
menu = z.read("MontereyMigration.app/Contents/Resources/MontereyMigration.command").decode()
ok("menu banner 0.2.7", "MontereyMigration 0.2.7" in menu)
common = z.read("MontereyMigration.app/Contents/Resources/lib/common.sh").decode()
ok("MM_VERSION 0.2.7 in artifact", 'MM_VERSION="0.2.7"' in common)
readme = z.read("MontereyMigration.app/Contents/Resources/README.md").decode()
ok("README 0.2.7 in artifact", "(0.2.7, testing)" in readme)
ok("dest mapping /Applications/MontereyMigration.app",
   roots == ["MontereyMigration.app"])
cmd_modes = [info[n].external_attr >> 16 for n in names if n.endswith(".command")]
ok("zip .command modes exactly 0100755 (0.2.7 exec-bit gate)",
   len(cmd_modes) == 6 and all(m == 0o100755 for m in cmd_modes))
ok("launcher restores script exec bits (0.2.7 mechanism)",
   b"/Phase-B-Installer-Media.command" in exe and b"/lib/space.sh" in exe
   and b"/MontereyMigration.command" in exe)
phase_b = z.read("MontereyMigration.app/Contents/Resources/Phase-B-Installer-Media.command").decode()
space = z.read("MontereyMigration.app/Contents/Resources/lib/space.sh").decode()
ok("script-free expand-full staging in artifact (0.2.7 mechanism)",
   "pkgutil --expand-full" in common and "mm_stage_app_from_pkg" in phase_b)
ok("no package-script staging target in phase B artifact",
   "installer -target" not in phase_b and "installer -target" not in common
   and "installer -target" not in space)
PYEOF
)
  echo "$OUT"
  check "identity+mapping assertions on assembled bytes" \
    "$([ "$(printf '%s' "$OUT" | grep -c '^BAD')" = 0 ] && [ "$(printf '%s' "$OUT" | grep -c '^OK')" = 27 ]; echo $?)"
else
  echo "SKIP: identity assertions, zip not built yet"
fi

echo "=== $PASS PASS, $FAIL FAIL ==="
[ "$FAIL" = 0 ]
