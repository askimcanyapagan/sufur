#!/bin/bash
# Builds a universal Sufur.app into build, or into the folder given as an argument.
# Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-build}/Sufur.app"
scripts/build-wimlib.sh

binaries=()
for arch in arm64 x86_64; do
    options=(-c release --triple "$arch-apple-macosx13.0" --scratch-path ".build/$arch")
    swift build "${options[@]}" --product Sufur
    binaries+=("$(swift build "${options[@]}" --show-bin-path)/Sufur")
done

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/wimlib"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/Sufur"
cp build/wimlib/wimlib-imagex "$app/Contents/MacOS/wimlib-imagex"
cp build/wimlib/COPYING build/wimlib/COPYING.GPLv3 build/wimlib/VERSION "$app/Contents/Resources/wimlib/"
cp Resources/Sufur.icns "$app/Contents/Resources/Sufur.icns"
cp LICENSE "$app/Contents/Resources/LICENSE"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Sufur</string>
<key>CFBundleIconFile</key><string>Sufur</string>
<key>CFBundleIdentifier</key><string>io.github.sufur.Sufur</string>
<key>CFBundleName</key><string>Sufur</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1.1</string>
<key>CFBundleVersion</key><string>10</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>tr</string></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSRemovableVolumesUsageDescription</key><string>Sufur writes the installer to the USB drive you choose.</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
# The hardened runtime keeps other programs from loading their code into Sufur.
codesign --force --options runtime --sign - "$app/Contents/MacOS/wimlib-imagex"
codesign --force --options runtime --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
