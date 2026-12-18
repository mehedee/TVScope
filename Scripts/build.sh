#!/bin/bash
# Builds dist/TV-Monitor.app with a bundled ADB, then dist/TV-Monitor-<version>.dmg.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="0.2.0"
BUILD="2"
TOOLS="${ADB_DIR:-}"
if [ -z "$TOOLS" ]; then
  for d in /opt/homebrew/share/android-commandlinetools/platform-tools "$HOME/Library/Android/sdk/platform-tools" /usr/local/share/android-commandlinetools/platform-tools; do
    [ -x "$d/adb" ] && TOOLS="$d" && break
  done
fi
[ -x "$TOOLS/adb" ] || { echo "Android platform-tools not found; set ADB_DIR" >&2; exit 1; }

swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="dist/TV-Monitor.app"
/bin/rm -rf "$app" dist/*.dmg dist/*.zip
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/TV.iconset
swift Scripts/Icon.swift .build/TV.iconset
iconutil -c icns .build/TV.iconset -o "$app/Contents/Resources/TV.icns"
cp "$bin/TVMonitor" "$app/Contents/MacOS/TVMonitor"
# Bundled ADB keeps Google's own signature; its licence notice ships alongside.
cp "$TOOLS/adb" "$app/Contents/MacOS/adb"
cp "$TOOLS/NOTICE.txt" "$app/Contents/Resources/ADB-NOTICE.txt"
grep '^Pkg.Revision' "$TOOLS/source.properties" | cut -d= -f2 > "$app/Contents/Resources/ADB-VERSION.txt"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.mehedee.TVMonitor</string>
<key>CFBundleName</key><string>TV-Monitor</string>
<key>CFBundleDisplayName</key><string>TV-Monitor</string>
<key>CFBundleExecutable</key><string>TVMonitor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>TV</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>TV-Monitor finds and talks to Android TVs on your home network.</string>
<key>NSBonjourServices</key><array><string>_adb._tcp</string><string>_adb-tls-connect._tcp</string><string>_adb-tls-pairing._tcp</string></array>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
codesign -dv "$app/Contents/MacOS/adb" 2>&1 | grep TeamIdentifier

stage=".build/dmg"
/bin/rm -rf "$stage"; mkdir -p "$stage"
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
dmg="dist/TV-Monitor-$VERSION.dmg"
hdiutil create -volname "TV-Monitor $VERSION" -srcfolder "$stage" -ov -format UDZO "$dmg" >/dev/null
hdiutil verify "$dmg" >/dev/null && echo "verified $dmg"
shasum -a 256 "$dmg" | tee "$dmg.sha256"
