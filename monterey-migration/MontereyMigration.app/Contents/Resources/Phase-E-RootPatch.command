#!/bin/bash
# Phase-E-RootPatch.command — root patches on Monterey, command
# line only. No OCLP GUI anywhere: this phase installs the pinned
# OpenCore-Patcher.pkg to the Monterey system volume with
# installer(8) (which places OpenCore-Patcher.app under
# /Library/Application Support/Dortania and the SUID privileged
# helper OCLP root patching requires), then runs the OCLP binary
# with --patch_sys_vol (OCLP 2.5.1 source: support/utilities.py
# defines the argument; support/arguments.py _sys_patch_handler
# runs PatchSysVolume.start_patch). start_patch returns
# silently with exit code 0 on every internal failure path
# (no patches required, can_patch False, support-package or
# root mount failure, sanity-check failure), so this phase
# never trusts the exit code: PHASE_E_PATCHED is recorded only
# on positive output evidence (see the patch gate below).
# Side effect, disclosed: _patch_root_vol also installs
# OCLP's auto-patcher LaunchAgent, which can prompt in a GUI
# window after future macOS updates. That window is not this
# package's route; stop, report it, and reapply with this
# phase by command line instead of using the GUI.
# Run booted into Monterey
# through OpenCore, from the staged copy on external1TB:
#   the staged MontereyMigration.app under the staging work dir
#   on external1TB (MontereyMigrationWork, or inside
#   AcademyCatalinaUpgrade when the volume root was unwritable)
# Dry run first; typed ARM; admin password for sudo is the only
# other input. Re-run after every Monterey update: updates wipe
# root patches, and this phase is the reapply route.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
. "$RES/lib/common.sh"
mm_init E

MODEL=$(inv_model); OS_VER=$(inv_os); BUILD=$(inv_build); RAM_GB=$(inv_ram_gb)
echo "Model: $MODEL | RAM: ${RAM_GB} GB | OS: $OS_VER (build $BUILD)"
[ "$MODEL" = "$EXPECTED_MODEL" ] || mm_fail "Model is $MODEL; this package is built only for $EXPECTED_MODEL. Nothing was changed."
echo "Gate model: PASS"
case "$OS_VER" in
  12.7.*) echo "Gate OS: PASS (Monterey $OS_VER; root patches target this system volume)" ;;
  *) mm_fail "Phase E runs only booted into Monterey 12.7.x through OpenCore, found $OS_VER. Boot Monterey first (PHASE-C.md). Nothing was changed." ;;
esac
[ "$BUILD" = "$TARGET_BUILD" ] || echo "Gate OS-build: WARN — expected $TARGET_BUILD, found $BUILD. Root patching proceeds for the installed build; record the difference."
[ "$(inv_ac)" = "yes" ] || mm_fail "Not on AC power. Connect the power adapter and re-run. Nothing was changed."
echo "Gate AC: PASS"

EXTERNAL_MOUNT_E="${MONTEREY_EXTERNAL_MOUNT:-/Volumes/external1TB}"
[ ! -L "$EXTERNAL_MOUNT_E" ] || mm_fail "external1TB mount $EXTERNAL_MOUNT_E is a symlink. Refusing to read the pinned package through a redirect. Nothing was changed."
[ -d "$EXTERNAL_MOUNT_E" ] || mm_fail "external1TB is not mounted at $EXTERNAL_MOUNT_E. The pinned OpenCore-Patcher.pkg is staged there; connect the external disk and re-run. Nothing was changed."
# Staging work dir: same candidate order phases A/B resolve
# (volume root may be unwritable; Academy subdir route). The
# pinned pkg's exact size identifies the real staging dir.
WORK_DIR_E=""
for _cand in "$EXTERNAL_MOUNT_E/MontereyMigrationWork" "$EXTERNAL_MOUNT_E/AcademyCatalinaUpgrade/MontereyMigrationWork"; do
  [ ! -L "$_cand" ] && [ ! -L "${_cand%/MontereyMigrationWork}" ] && [ ! -L "$_cand/OpenCore-Patcher.pkg" ] || continue
  if [ -f "$_cand/OpenCore-Patcher.pkg" ] && [ "$(file_size "$_cand/OpenCore-Patcher.pkg")" = "$OCLP_SIZE" ]; then
    WORK_DIR_E="$_cand"; break
  fi
done
[ -n "$WORK_DIR_E" ] || mm_fail "Pinned OpenCore-Patcher.pkg ($OCLP_SIZE bytes) not found in either staging work dir under $EXTERNAL_MOUNT_E (MontereyMigrationWork or AcademyCatalinaUpgrade/MontereyMigrationWork). Run phases S, A, B on Catalina first. Nothing was changed."
echo "Staging work dir: $WORK_DIR_E"
OCLP_PKG="$WORK_DIR_E/OpenCore-Patcher.pkg"
mm_gate_state_writable
mm_gate_admin "installing OpenCore-Patcher.pkg to the Monterey system volume and root patching"
mm_verify_pin "$OCLP_PKG" "$OCLP_SIZE" 256 "$OCLP_SHA256" "OpenCore-Patcher.pkg"
mm_verify_oclp_signature "$OCLP_PKG"

DISPLAY="${MONTEREY_TEST_DISPLAY:-$(system_profiler SPDisplaysDataType 2>/dev/null)}"
if printf '%s' "$DISPLAY" | grep -qi "Intel HD Graphics 4000" && printf '%s' "$DISPLAY" | grep -qi "Metal"; then
  echo "Gate graphics: PASS already — Intel HD Graphics 4000 with Metal reported; root patches are already active. Nothing to do; run phase D."
  mm_state "PHASE_E_ALREADY_PATCHED os=$OS_VER build=$BUILD"
  exit 0
fi
echo "Gate graphics: root patches not active yet (no Metal reported for HD 4000); patching is required."

CSR="${MONTEREY_TEST_CSR:-$(csrutil status 2>/dev/null)}"
echo "csrutil: ${CSR:-unavailable}"
if printf '%s' "$CSR" | grep -qi "disabled\|custom"; then
  echo "Gate SIP: PASS (lowered as designed by the OpenCore configuration; permanent flag)"
else
  mm_fail "SIP reports fully enabled, which cannot hold HD 4000 root patches. This system was probably not booted through the OpenCore installed by phase B. Reboot holding Option, pick EFI Boot, then Monterey, and re-run phase E. Nothing was changed."
fi

BACKUP_OK=1; TM_DEST_LINE=""; TM_LATEST=""; BACKUP_AGE="none"
if ! mm_arm "install pinned OpenCore-Patcher.pkg to the Monterey system volume (installer -target /) and run OpenCore-Patcher --patch_sys_vol by command line to apply HD 4000 root patches. No OCLP GUI; note OCLP also installs its auto-patcher LaunchAgent, which can prompt in a GUI window after future updates — that window is not this package's route. A reboot is required after patching; this script will ask before rebooting."; then
  exit 0
fi

echo "Installing pinned OpenCore-Patcher.pkg to / (admin password prompt is expected) ..."
sudo installer -pkg "$OCLP_PKG" -target / || mm_fail "OpenCore-Patcher.pkg installation to the Monterey system volume failed. Root patches were not applied. Report the output above exactly."
OCLP_SYS_APP="${MONTEREY_TEST_OCLP_SYS_APP:-/Library/Application Support/Dortania/OpenCore-Patcher.app}"
OCLP_BIN="$OCLP_SYS_APP/Contents/MacOS/OpenCore-Patcher"
[ -x "$OCLP_BIN" ] || mm_fail "OCLP binary missing at $OCLP_BIN after package install. STOP — no GUI fallback exists. Report exactly."
OCLP_APP_VER=$(app_short_version "$OCLP_SYS_APP")
[ "$OCLP_APP_VER" = "$OCLP_VERSION" ] || mm_fail "Installed OpenCore-Patcher.app version is '${OCLP_APP_VER:-unreadable}', not pinned $OCLP_VERSION. STOP — refusing to root patch with an unpinned app."
[ -x "${MONTEREY_TEST_HELPER:-/Library/PrivilegedHelperTools/com.dortania.opencore-legacy-patcher.privileged-helper}" ] || mm_fail "OCLP privileged helper missing after package install; root patching would fail. STOP and report exactly."
echo "Gate OCLP-installed: PASS ($OCLP_SYS_APP version $OCLP_APP_VER, privileged helper present)"

# Analytics opt-out is best-effort only, not proven: this
# defaults write may not have flushed to the legacy plist file
# OCLP reads before the binary starts, and OCLP starts its
# analytics thread at process entry.
defaults write com.dortania.opencore-legacy-patcher DisableCrashAndAnalyticsReporting -bool true 2>/dev/null || true
echo "Applying root patches by command line: $OCLP_BIN --patch_sys_vol ..."
# Positive-evidence gate (OCLP 2.5.1 sys_patch/sys_patch.py):
# start_patch returns with exit code 0 on internal failure, so
# the exit code proves nothing. _rebuild_root_volume logs
# "- Patching complete" and "Please reboot the machine for
# patches to take effect" only after the kernel cache rebuild
# and the new APFS snapshot succeed; _execute_patchset logs
# "- Installing Patchset: ..." per patchset. Require all
# three, and no failure line ("Cannot continue",
# "cannot continue", "No Root Patches required"), before
# recording PHASE_E_PATCHED. Anything else is unproven: STOP,
# record nothing as patched.
PATCH_LOG="$STATE_DIR/phase-E-oclp-patch.log"
"$OCLP_BIN" --patch_sys_vol 2>&1 | tee "$PATCH_LOG"
_patch_rc=${PIPESTATUS[0]}
[ "$_patch_rc" = 0 ] || mm_fail "OCLP --patch_sys_vol exited $_patch_rc. Root patch state is unproven and PHASE_E_PATCHED was not recorded; do not update macOS. Report the output above exactly and re-run phase E only on owner ruling."
_patch_fail=""
[ -z "$_patch_fail" ] && grep -qF "Cannot continue" "$PATCH_LOG" && _patch_fail="output contains 'Cannot continue'"
[ -z "$_patch_fail" ] && grep -qF "cannot continue" "$PATCH_LOG" && _patch_fail="output contains 'cannot continue'"
[ -z "$_patch_fail" ] && grep -qF "No Root Patches required" "$PATCH_LOG" && _patch_fail="output says no root patches were required, but graphics reported no Metal before patching"
[ -n "$_patch_fail" ] || grep -qF -- "- Installing Patchset:" "$PATCH_LOG" || _patch_fail="output has no '- Installing Patchset:' line"
[ -n "$_patch_fail" ] || grep -qF -- "- Patching complete" "$PATCH_LOG" || _patch_fail="output has no '- Patching complete' line"
[ -n "$_patch_fail" ] || grep -qF "Please reboot the machine for patches to take effect" "$PATCH_LOG" || _patch_fail="output has no 'Please reboot the machine for patches to take effect' line"
[ -z "$_patch_fail" ] || mm_fail "OCLP --patch_sys_vol exited 0 but patching is unproven: $_patch_fail. PHASE_E_PATCHED was not recorded. OCLP 2.5.1 returns exit 0 on internal patch failure, so completion is never claimed from the exit code. Do not update macOS; report the output above (also in $PATCH_LOG) exactly and re-run phase E only on owner ruling."
echo "Gate patch-evidence: PASS (patchset install, '- Patching complete', and reboot lines present in OCLP output; no failure line)"
mm_state "PHASE_E_PATCHED os=$OS_VER build=$BUILD"
echo "Phase E patch run completed. A reboot through OpenCore is required before phase D can verify Metal acceleration."
printf "Type REBOOT to reboot now, anything else to reboot yourself later: "
IFS= read -r _rb || _rb=""
if [ "$_rb" = "REBOOT" ]; then
  echo "Rebooting. Hold Option if needed, pick EFI Boot, then Monterey. Then run phase D from the staged app on external1TB."
  sudo reboot
else
  echo "Not rebooting. Reboot through OpenCore (EFI Boot, then Monterey), then run phase D from the staged app on external1TB."
fi
