#!/bin/bash
# Phase-D-Verify.command — post-install verification on Monterey.
# Read-only. Prints one PASS, FAIL, WARN, or MANUAL line per check and
# exits non-zero if any check FAILs. Run booted into the Monterey
# volume through OpenCore, after root patches and a reboot.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
. "$RES/lib/common.sh"
mm_init D
# Only writes in this phase: phase log + state line. Probe in
# the open, before any verdict is recorded.
mm_gate_state_writable

PASS=0; FAIL=0; WARN=0; MANUAL=0
line() { # $1 verdict, $2 label, $3 detail
  echo "$1: $2 — $3"
  case "$1" in
    PASS) PASS=$(( PASS + 1 )) ;;
    FAIL) FAIL=$(( FAIL + 1 )) ;;
    WARN) WARN=$(( WARN + 1 )) ;;
    MANUAL) MANUAL=$(( MANUAL + 1 )) ;;
  esac
}

MODEL=$(inv_model); OS_VER=$(inv_os); BUILD=$(inv_build); RAM_GB=$(inv_ram_gb)
echo "Model: $MODEL | RAM: ${RAM_GB} GB | OS: $OS_VER (build $BUILD)"
if [ "$MODEL" = "$EXPECTED_MODEL" ]; then line PASS model "$MODEL"; else line FAIL model "expected $EXPECTED_MODEL, found $MODEL"; fi
case "$OS_VER" in
  12.7.*) line PASS os-version "Monterey $OS_VER" ;;
  *) line FAIL os-version "expected Monterey 12.7.x, found $OS_VER — phase D runs only on the Monterey volume" ;;
esac
if [ "$BUILD" = "$TARGET_BUILD" ]; then line PASS os-build "$BUILD (12.7.6 final)"; else line WARN os-build "expected $TARGET_BUILD, found $BUILD — record the difference; do not update to chase it"; fi
if [ "$RAM_GB" -lt 8 ]; then line WARN ram "${RAM_GB} GB — expected on this rig; Monterey will swap under load"; else line PASS ram "${RAM_GB} GB"; fi

# Graphics acceleration: HD 4000 root patches must give Metal + full VRAM.
DISPLAY="${MONTEREY_TEST_DISPLAY:-$(system_profiler SPDisplaysDataType 2>/dev/null)}"
if printf '%s' "$DISPLAY" | grep -qi "Intel HD Graphics 4000"; then
  if printf '%s' "$DISPLAY" | grep -qi "Metal"; then
    line PASS graphics "Intel HD Graphics 4000 with Metal reported — root patches active"
  else
    line FAIL graphics "Intel HD Graphics 4000 present but no Metal reported — root patches missing or wiped; reapply by running phase E (command line, no OCLP GUI)"
  fi
else
  line FAIL graphics "Intel HD Graphics 4000 not reported by system_profiler"
fi
printf '%s\n' "$DISPLAY" | grep -iE "Chipset Model|VRAM|Metal|Resolution" | head -6 || true

# SIP state: lowered permanently on this volume is the design, stated.
CSR="${MONTEREY_TEST_CSR:-$(csrutil status 2>/dev/null)}"
echo "csrutil: ${CSR:-unavailable}"
if printf '%s' "$CSR" | grep -qi "disabled\|custom"; then
  line WARN sip "lowered as designed for HD 4000 root patches (permanent flag, not a defect)"
else
  line FAIL sip "SIP reports fully enabled, which cannot hold HD 4000 root patches on Monterey — boot through OpenCore and reapply root patches with phase E"
fi

WIFI="${MONTEREY_TEST_WIFI:-$(system_profiler SPAirPortDataType 2>/dev/null)}"
if printf '%s' "$WIFI" | grep -qi "Status: Connected"; then line PASS wifi "connected"
elif printf '%s' "$WIFI" | grep -qi "Wi-Fi\|AirPort"; then line WARN wifi "interface present, not connected — join a network and re-run"
else line FAIL wifi "no Wi-Fi interface reported"; fi

BT="${MONTEREY_TEST_BLUETOOTH:-$(system_profiler SPBluetoothDataType 2>/dev/null)}"
if printf '%s' "$BT" | grep -qi "Bluetooth"; then line PASS bluetooth "controller reported"; else line FAIL bluetooth "no Bluetooth controller reported"; fi

AUDIO="${MONTEREY_TEST_AUDIO:-$(system_profiler SPAudioDataType 2>/dev/null)}"
if printf '%s' "$AUDIO" | grep -qi "Built-in\|Internal Speakers\|Headphone"; then line PASS audio "built-in audio reported"
elif [ -n "$AUDIO" ]; then line WARN audio "audio devices reported, built-in path unclear — playback is not proven by this script (named manual exception if the owner checks it by ear)"
else line FAIL audio "no audio devices reported"; fi

# Sleep/wake cannot be proven by a read-only script. This is a
# named exception to the command-line-only standard: a physical
# lid check, assigned explicitly, not a GUI step.
line MANUAL sleep-wake "named CLI-only exception (physical check): close the lid for 60 seconds, open it, confirm wake to the login or desktop screen; record PASS or FAIL by hand"
pmset -g 2>/dev/null | head -12 || true

JAVADISTRO_APP="${MONTEREY_JAVADISTRO_APP:-/Applications/JavaDistro.app}"
if [ -d "$JAVADISTRO_APP" ]; then
  JV=$(defaults read "$JAVADISTRO_APP/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo unknown)
  line PASS javadistro "present at $JAVADISTRO_APP (version $JV); launch and catalogue load are not checked by this script (named manual exception if the owner checks them)"
else
  line WARN javadistro "not in /Applications on the Monterey volume — install from the catalogue after phase D (launch check is a named manual exception, not assigned here)"
fi

echo "Phase D summary: $PASS PASS, $FAIL FAIL, $WARN WARN, $MANUAL MANUAL"
mm_state "PHASE_D pass=$PASS fail=$FAIL warn=$WARN manual=$MANUAL os=$OS_VER build=$BUILD"
if [ "$FAIL" -gt 0 ]; then
  echo "Phase D verdict: FAIL — do not make OpenCore the default boot; Catalina remains the fallback. Report the FAIL lines exactly."
  exit 1
fi
echo "Phase D verdict: PASS with $WARN warning(s) and $MANUAL manual check(s) outstanding."
echo "Rollback remains: reboot holding Option, pick Macintosh HD (Catalina, internal disk). Monterey volume deletion and OpenCore EFI removal are documented in README.md."
echo "Installer partition cleanup gate (not run here; phase D is read-only): keeping the Install macOS Monterey partition on the external disk is the recovery route. To reclaim its 20 GB into the Monterey container after this PASS and a clean Monterey reboot through OpenCore, read identifiers live from diskutil list, then run exactly: sudo diskutil eraseVolume free none <installer-partition-id> ; sudo diskutil apfs resizeContainer <Monterey-container-store-id> 0 ; verify with diskutil apfs list that the container ceiling grew back to about 100 GB. Never eraseVolume external1TB, Ubuntu, either booter, the Monterey APFS partition, or anything internal."
