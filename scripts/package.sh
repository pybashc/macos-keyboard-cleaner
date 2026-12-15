#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk -F'"' '/^version =/{print $2;exit}' Cargo.toml)
app="dist/KeyRinse.app"
mkdir -p dist
stage=$(mktemp -d dist/stage.XXXXXX)
bundle="$stage/KeyRinse.app"
mkdir -p "$bundle/Contents/MacOS"
binary="$bundle/Contents/MacOS/KeyRinse"
if [[ ${1:-} == --universal ]]; then
    for arch in aarch64 x86_64; do
        cargo build --locked --release --target "$arch-apple-darwin"
    done
    lipo -create target/{aarch64,x86_64}-apple-darwin/release/keyrinse -output "$binary"
    # Some lipo versions interpret a second architecture as another input.
    for arch in arm64 x86_64; do
        lipo "$binary" -verify_arch "$arch"
    done
    flavor=universal
else
    cargo build --locked --release
    cp target/release/keyrinse "$binary"
    flavor=$(uname -m)
fi
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>KeyRinse</string>
<key>CFBundleExecutable</key><string>KeyRinse</string>
<key>CFBundleIdentifier</key><string>com.github.pybashc.KeyRinse</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$bundle/Contents/Info.plist"
codesign --force --options runtime --sign - "$bundle"
codesign --verify --strict --verbose "$bundle"
if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
mv "$bundle" "$app"
zip="KeyRinse-$version-$flavor.zip"
ditto -c -k --keepParent --norsrc "$app" "$stage/$zip"
mv "$stage/$zip" dist/
(cd dist && shasum -a 256 "$zip" > "$zip.sha256")
