#!/bin/bash
set -euo pipefail
helper="$1/Contents/Helpers/KeyRinse Updates.app"
version="$2"
mkdir -p "$helper/Contents/MacOS" "$helper/Contents/Frameworks" "$helper/Contents/Resources"
ditto target/sparkle/Sparkle.framework "$helper/Contents/Frameworks/Sparkle.framework"
cp target/sparkle/LICENSE "$helper/Contents/Resources/Sparkle-LICENSE.txt"
cp "$1/Contents/Resources/KeyRinse.icns" "$helper/Contents/Resources/"
xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -Os -Wall -Werror -fobjc-arc \
    -Ftarget/sparkle -framework Cocoa -framework Sparkle -Wl,-rpath,@executable_path/../Frameworks \
    src/updates.m -o "$helper/Contents/MacOS/Updates"
cat > "$helper/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>KeyRinse Updates</string>
<key>CFBundleExecutable</key><string>Updates</string>
<key>CFBundleIdentifier</key><string>com.github.pybashc.KeyRinse.Updates</string>
<key>CFBundleIconFile</key><string>KeyRinse.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# The ad-hoc helper has no Apple team ID matching Sparkle. This entitlement
# must never be applied to the trusted input process.
codesign --force --options runtime --sign - --entitlements scripts/updater.entitlements "$helper"
