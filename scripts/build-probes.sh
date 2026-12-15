#!/bin/bash
set -euo pipefail
for build in 1 2; do
    app="target/probes/$build/KeyRinse Permission Test.app"
    mkdir -p "$app/Contents/MacOS"
    xcrun clang -arch x86_64 -arch arm64 -mmacosx-version-min=13.0 -DTEST_BUILD=$build \
        -fobjc-arc -Wall -Werror -framework Cocoa -framework ApplicationServices \
        scripts/permission-probe.m -o "$app/Contents/MacOS/PermissionTest"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>KeyRinse Permission Test</string>
<key>CFBundleIdentifier</key><string>com.github.pybashc.KeyRinse.PermissionTest</string>
<key>CFBundleExecutable</key><string>PermissionTest</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.$build</string>
<key>CFBundleVersion</key><string>$build</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
done
