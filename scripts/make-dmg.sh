#!/bin/bash
# Packs build/Sufur.app into build/Sufur-<version>.dmg with a shortcut to Applications.
# Run scripts/build-app.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/Sufur.app
[ -d "$app" ] || { echo "$app is missing; run scripts/build-app.sh first" >&2; exit 1; }
codesign --verify --deep --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
dmg="build/Sufur-$version.dmg"

stage="$(mktemp -d /tmp/sufur-dmg.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Sufur.app"
ln -s /Applications "$stage/Applications"
cp LICENSE "$stage/LICENSE.txt"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "Sufur $version" -srcfolder "$stage" "$dmg"
hdiutil verify -quiet "$dmg"
echo "$dmg"
