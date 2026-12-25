#!/bin/bash
# Builds dist/TVScope.app with a bundled ADB, then dist/TVScope-<version>.dmg, both signed.
# To notarize as well, set NOTARY_PROFILE to a profile saved with `xcrun notarytool store-credentials`.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="0.5.0"
BUILD="5"
TOOLS="${ADB_DIR:-}"
if [ -z "$TOOLS" ]; then
  for d in /opt/homebrew/share/android-commandlinetools/platform-tools "$HOME/Library/Android/sdk/platform-tools" /usr/local/share/android-commandlinetools/platform-tools; do
    [ -x "$d/adb" ] && TOOLS="$d" && break
  done
fi
[ -x "$TOOLS/adb" ] || { echo "Android platform-tools not found; set ADB_DIR" >&2; exit 1; }

# Release build that also emits constant values so App Intents (Shortcuts, Siri) metadata can be extracted,
# which Xcode does automatically for app targets but SwiftPM does not.
meta=".build/appintents"
/bin/rm -rf "$meta"; mkdir -p "$meta"
printf '%s' '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","_IntentValueRepresentable","_AssistantIntentsProvider","_GenerativeFunctionExtractable","IntentValueQuery","Resolver"]' > "$meta/protocols.json"
touch Sources/TVScope/App.swift  # an up-to-date build would not write the constant values again
swift build -c release -Xswiftc -emit-const-values-path -Xswiftc "$PWD/$meta/TVScope.swiftconstvalues" \
  -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file -Xswiftc -Xfrontend -Xswiftc "$PWD/$meta/protocols.json"
bin="$(swift build -c release --show-bin-path)"
ls "$PWD"/Sources/TVScope/*.swift > "$meta/sources.txt"
echo "$PWD/$meta/TVScope.swiftconstvalues" > "$meta/consts.txt"
xcrun appintentsmetadataprocessor --output "$meta/out" --toolchain-dir "$(dirname "$(dirname "$(dirname "$(xcrun --find swift)")")")" \
  --module-name TVScope --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
  --platform-family macOS --deployment-target 14.0 --target-triple arm64-apple-macos14.0 \
  --source-file-list "$meta/sources.txt" --swift-const-vals-list "$meta/consts.txt" --quiet-warnings
app="dist/TVScope.app"
/bin/rm -rf "$app" dist/*.dmg dist/*.zip
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/TV.iconset
swift Scripts/Icon.swift .build/TV.iconset
iconutil -c icns .build/TV.iconset -o "$app/Contents/Resources/TV.icns"
# SwiftPM records the deployment target as the SDK version, and macOS then draws the app with its pre-26 look (no glass).
xcrun vtool -set-build-version macos 14.0 "$(xcrun --show-sdk-version)" -replace -output "$app/Contents/MacOS/TVScope" "$bin/TVScope"
cp -R "$meta/out/Metadata.appintents" "$app/Contents/Resources/"
# Bundled ADB keeps Google's own signature; its licence notice ships alongside.
cp "$TOOLS/adb" "$app/Contents/MacOS/adb"
cp "$TOOLS/NOTICE.txt" "$app/Contents/Resources/ADB-NOTICE.txt"
grep '^Pkg.Revision' "$TOOLS/source.properties" | cut -d= -f2 > "$app/Contents/Resources/ADB-VERSION.txt"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.mehedee.TVScope</string>
<key>CFBundleName</key><string>TVScope</string>
<key>CFBundleDisplayName</key><string>TVScope</string>
<key>CFBundleExecutable</key><string>TVScope</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>TV</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>TVScope finds and talks to Android TVs on your home network.</string>
<key>NSBonjourServices</key><array><string>_adb._tcp</string><string>_adb-tls-connect._tcp</string><string>_adb-tls-pairing._tcp</string><string>_androidtvremote2._tcp</string><string>_googlecast._tcp</string></array>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --options runtime --timestamp --sign "Developer ID Application" "$app"
codesign --verify --strict --deep "$app"
codesign -dv "$app/Contents/MacOS/adb" 2>&1 | grep TeamIdentifier

stage=".build/dmg"
/bin/rm -rf "$stage"; mkdir -p "$stage"
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
cp "$app/Contents/Resources/TV.icns" "$stage/.VolumeIcon.icns"
dmg="dist/TVScope-$VERSION.dmg"
rw=".build/TVScope-rw.dmg"
/bin/rm -f "$rw"
hdiutil create -volname "TVScope $VERSION" -srcfolder "$stage" -ov -format UDRW "$rw" >/dev/null
mount="$(mktemp -d /tmp/tvm-dmg.XXXX)"
hdiutil attach "$rw" -mountpoint "$mount" -nobrowse -quiet
SetFile -a C "$mount"            # use .VolumeIcon.icns as the volume icon
SetFile -a V "$mount/.VolumeIcon.icns"
hdiutil detach "$mount" -quiet
hdiutil convert "$rw" -format UDZO -o "$dmg" -ov >/dev/null
/bin/rm -f "$rw"
codesign --force --timestamp --sign "Developer ID Application" "$dmg"
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"
fi
hdiutil verify "$dmg" >/dev/null && echo "verified $dmg"
shasum -a 256 "$dmg" | tee "$dmg.sha256"
