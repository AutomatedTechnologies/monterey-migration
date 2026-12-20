# Launcher stub build

`MontereyMigration.c` is compiled off-machine to a native Mach-O
x86_64 executable, minimum macOS 10.15, ad-hoc signed, no UUID
load command (deterministic bytes for identical input):

    clang -target x86_64-apple-darwin19 -O2 -fno-stack-protector -fno-builtin \
        -c MontereyMigration.c -o MontereyMigration.o
    ld.lld -flavor darwin -arch x86_64 \
        -platform_version macos 10.15.0 10.15.0 \
        -adhoc_codesign -no_uuid \
        -o MontereyMigration MontereyMigration.o libSystem.tbd

`libSystem.tbd` is a link-time stub naming only the libSystem
symbols the stub imports; at runtime dyld binds the real
/usr/lib/libSystem.B.dylib on the rig. `tools/build-zip.py` runs
exactly this and installs the result as
MontereyMigration.app/Contents/MacOS/MontereyMigration.
