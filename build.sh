#!/bin/bash
# Builds WorkshopHub.app (unsigned) and packs build/WorkshopHub-unsigned.ipa.
# Sign it afterwards with your own Apple ID or certificate (see README.md).
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"
VEND="$ROOT/Vendor/LCModHub"
DEPS="$VEND/build/deps/ios"
OUT="$ROOT/build"
APP="$OUT/Payload/WorkshopHub.app"
BUNDLE_ID="${BUNDLE_ID:-com.example.workshophub}"
VERSION="1.1"

bash "$ROOT/scripts/fetch_lcmodhub.sh"

if [[ ! -f "$DEPS/lib/libzstd.a" || ! -f "$DEPS/lib/libarchive.a" ]]; then
  command -v cmake >/dev/null || { echo "cmake is needed: brew install cmake" >&2; exit 1; }
  echo "Building zstd/liblzma/libarchive (needs cmake on PATH)…"
  bash "$VEND/scripts/build_deps.sh"
fi

rm -rf "$OUT/Payload" "$OUT/WorkshopHub-unsigned.ipa"; mkdir -p "$APP"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"

xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$SDK" \
  -fobjc-arc -fblocks -O2 -g0 -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
  -DLCMH_USE_LIBARCHIVE=1 -DLCMH_USE_ZSTD=1 -DLCMH_BUILD_COMMIT="@\"workshophub\"" \
  -I"$DEPS/include" -I"$VEND/Sources" \
  -framework Foundation -framework UIKit -framework Security -framework QuartzCore \
  -framework CoreGraphics -framework CoreImage -framework UniformTypeIdentifiers -framework WebKit \
  "$ROOT"/Sources/*.m \
  "$VEND/Sources/LCMHCommon.m" \
  "$VEND/Sources/LCMHZipArchive.m" \
  "$VEND/Sources/LCMHNexusClient.m" \
  "$VEND/Sources/LCMHSteamWorkshopClient.m" \
  "$VEND/Sources/LCMHSteamAuthVC.m" \
  "$DEPS/lib/libarchive.a" "$DEPS/lib/liblzma.a" "$DEPS/lib/libzstd.a" -lz -liconv -lbz2 -lxml2 \
  -o "$APP/WorkshopHub"

cp "$ROOT/Resources/games.json" "$APP/games.json"

# Icons (loose PNGs; no asset catalog needed)
ICON="$ROOT/Resources/AppIcon1024.png"
for spec in "AppIcon60x60@2x.png 120" "AppIcon60x60@3x.png 180" "AppIcon76x76@2x~ipad.png 152" "AppIcon83.5x83.5@2x~ipad.png 167"; do
  set -- $spec; sips -z "$2" "$2" "$ICON" --out "$APP/$1" >/dev/null
done

cat > "$APP/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>WorkshopHub</string>
  <key>CFBundleDisplayName</key><string>Workshop Hub</string>
  <key>CFBundleExecutable</key><string>WorkshopHub</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleSupportedPlatforms</key><array><string>iPhoneOS</string></array>
  <key>MinimumOSVersion</key><string>15.0</string>
  <key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
  <key>UIRequiredDeviceCapabilities</key><array><string>arm64</string></array>
  <key>UILaunchScreen</key><dict/>
  <key>UIApplicationSceneManifest</key><dict>
    <key>UIApplicationSupportsMultipleScenes</key><false/>
    <key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict>
      <key>UISceneConfigurationName</key><string>Default</string>
      <key>UISceneDelegateClassName</key><string>WHSceneDelegate</string>
    </dict></array></dict>
  </dict>
  <key>UIApplicationSupportsIndirectInputEvents</key><true/>
  <key>UISupportedInterfaceOrientations</key><array>
    <string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>
  <key>UISupportedInterfaceOrientations~ipad</key><array>
    <string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string>
    <string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>
  <key>CFBundleIcons</key><dict><key>CFBundlePrimaryIcon</key><dict><key>CFBundleIconFiles</key><array><string>AppIcon60x60</string></array></dict></dict>
  <key>CFBundleIcons~ipad</key><dict><key>CFBundlePrimaryIcon</key><dict><key>CFBundleIconFiles</key><array>
    <string>AppIcon60x60</string><string>AppIcon76x76</string><string>AppIcon83.5x83.5</string></array></dict></dict>
  <key>UIFileSharingEnabled</key><true/>
  <key>LSSupportsOpeningDocumentsInPlace</key><true/>
</dict></plist>
EOF
plutil -lint "$APP/Info.plist" >/dev/null

(cd "$OUT" && ditto -c -k --norsrc --noextattr --noqtn --keepParent Payload WorkshopHub-unsigned.ipa)
echo "Built $OUT/WorkshopHub-unsigned.ipa"
