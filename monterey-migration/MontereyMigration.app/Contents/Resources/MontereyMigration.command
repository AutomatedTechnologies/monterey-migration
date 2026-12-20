#!/bin/bash
# MontereyMigration.command — phase menu. Every phase is dry-run first
# (phase D is read-only). Phase C is documentation: your hands.
set -u
RES="$(cd "$(dirname "$0")" && pwd)"
echo "MontereyMigration 0.2.0 — MacBookAir5,2, Catalina to Monterey 12.7.6"
echo "PERMANENT FLAGS: unsupported by Apple; SIP lowered permanently on the Monterey volume; root patches wiped by updates, reapply required; no delta updates; Monterey security frozen 2024-07-29; 4 GB RAM performance limits apply."
echo ""
echo "  S  Space: shrink external1TB by 100 GB, create Monterey container (dry run, then ARM; run first if A stops on space)"
echo "  A  Fetch and verify pinned artifacts (dry run, then ARM)"
echo "  B  Installer media and Monterey volume (dry run, then ARM)"
echo "  C  Open PHASE-C.md (your hands, screen by screen)"
echo "  D  Post-install verification on Monterey (read-only)"
echo "  R  Open README.md (flags, rollback, removal)"
printf "Choose S, A, B, C, D, or R: "
IFS= read -r CHOICE || CHOICE=""
case "$CHOICE" in
  S|s) exec bash "$RES/Phase-S-Space.command" ;;
  A|a) exec bash "$RES/Phase-A-Fetch-Verify.command" ;;
  B|b) exec bash "$RES/Phase-B-Installer-Media.command" ;;
  C|c) open "$RES/PHASE-C.md" ;;
  D|d) exec bash "$RES/Phase-D-Verify.command" ;;
  R|r) open "$RES/README.md" ;;
  *) echo "No phase chosen. Nothing was changed." ;;
esac
