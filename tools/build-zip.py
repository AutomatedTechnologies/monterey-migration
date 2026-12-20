#!/usr/bin/env python3
"""Sync docs into the .app Resources and build the deterministic zip.
Zip root is MontereyMigration.app only, mirroring the CatalinaUpgrade
precedent (Distro requires an .app bundle in the archive). Fixed
timestamp, sorted entries, exec bits preserved for scripts."""
import hashlib
import shutil
import zipfile
from pathlib import Path

BASE = Path(__file__).resolve().parent.parent
PKG = BASE / "monterey-migration"
APP = PKG / "MontereyMigration.app"
RES = APP / "Contents" / "Resources"
ZIP = BASE / "MontereyMigration-0.1.0.zip"
FIXED_DATE = (2026, 12, 19, 23, 41, 0)

for doc in ("README.md", "PIN.md", "PHASE-C.md"):
    shutil.copyfile(PKG / doc, RES / doc)

entries = [("MontereyMigration.app", APP)]
for path in sorted(APP.rglob("*")):
    arc = "MontereyMigration.app/" + str(path.relative_to(APP))
    entries.append((arc, path))
entries.sort(key=lambda e: e[0])

with zipfile.ZipFile(ZIP, "w", zipfile.ZIP_DEFLATED) as z:
    for arc, path in entries:
        info = zipfile.ZipInfo(arc + ("/" if path.is_dir() else ""), FIXED_DATE)
        if path.is_dir():
            info.external_attr = 0o40755 << 16
            z.writestr(info, b"")
        else:
            mode = 0o100755 if path.suffix == ".command" or path.parent.name == "MacOS" or path.suffix == ".sh" else 0o100644
            info.external_attr = mode << 16
            z.writestr(info, path.read_bytes())

data = ZIP.read_bytes()
print(f"{ZIP.name} {len(data)} bytes sha256 {hashlib.sha256(data).hexdigest()}")
with zipfile.ZipFile(ZIP) as z:
    for name in z.namelist():
        print(name)
