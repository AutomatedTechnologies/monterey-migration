#!/bin/bash
# MontereyMigration.command — phase menu. Every phase is dry-run first
# (phase D is read-only). Phase C is boot selection only; every
# other step is scripted command line. No OCLP GUI anywhere.
# Menu C/R print the documents in Terminal; no GUI step is
# assigned. Named exception: double-clicking the .app opens
# Terminal (wrapper), which is optional — the command-line
# route is running this menu script with bash directly.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
echo "MontereyMigration 0.2.5 — MacBookAir5,2, Catalina (internal) to Monterey 12.7.6 (external)"
echo "PERMANENT FLAGS: unsupported by Apple; SIP lowered permanently on the Monterey volume; root patches wiped by updates, reapply required; no delta updates; Monterey security frozen 2024-07-29; 4 GB RAM performance limits apply."
echo ""
echo "  S  Space: shrink external1TB LV+PV by 100 GB, create Monterey container (dry run, then ARM; run first)"
echo "  A  Fetch and verify pinned artifacts (dry run, then ARM)"
echo "  B  Installer media, OpenCore build + EFI install by command line (dry run, then ARM)"
echo "  C  Print PHASE-C.md (boot selection only)"
echo "  E  Root patches on Monterey by command line (dry run, then ARM; after first Monterey boot)"
echo "  D  Post-install verification on Monterey (read-only)"
echo "  R  Print README.md (flags, rollback, removal)"
printf "Choose S, A, B, C, E, D, or R: "
IFS= read -r CHOICE || CHOICE=""
case "$CHOICE" in
  S|s) exec bash "$RES/Phase-S-Space.command" ;;
  A|a) exec bash "$RES/Phase-A-Fetch-Verify.command" ;;
  B|b) exec bash "$RES/Phase-B-Installer-Media.command" ;;
  C|c) cat "$RES/PHASE-C.md" ;;
  E|e) exec bash "$RES/Phase-E-RootPatch.command" ;;
  D|d) exec bash "$RES/Phase-D-Verify.command" ;;
  R|r) cat "$RES/README.md" ;;
  *) echo "No phase chosen. Nothing was changed." ;;
esac
