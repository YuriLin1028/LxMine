#!/bin/bash
# 本机私测，使用 Command Line Tools，无需下载第三方依赖。
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -d AppleResources ]]; then ./prepare-resources.sh; fi
./verify-assets.sh "$PWD/AppleResources"
out=${1:-"$HOME/Applications/LxMine-Test"}
mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
setting() { awk -v key="$1" '$1==key {print $3;exit}' Config/App.xcconfig; }
version=$(setting MARKETING_VERSION)
build=$(setting CURRENT_PROJECT_VERSION)
id=$(setting PRODUCT_BUNDLE_IDENTIFIER)
target=$(setting MACOSX_DEPLOYMENT_TARGET)
arch=$(uname -m)
artifact="$out/LxMine-$version-$arch-$(date +%Y%m%d-%H%M%S)"
mkdir "$artifact"
app="$work/LxMine.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/AppIcon.iconset"
xcrun swiftc -parse-as-library -whole-module-optimization -O -target "$arch-apple-macosx$target" Sources/*.swift -o "$app/Contents/MacOS/LxMine"
for s in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [[ $scale == 2 ]]; then suffix="@2x"; fi
    sips -z "$((s*scale))" "$((s*scale))" Sources/Assets.xcassets/AppIcon.appiconset/Icon.png --out "$work/AppIcon.iconset/icon_${s}x${s}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$work/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp -R AppleResources "$app/Contents/Resources/"
cp ../../LICENSE ../../NOTICE.md "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>CFBundleExecutable</key><string>LxMine</string>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>LxMine</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>LSMinimumSystemVersion</key><string>$target</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>仅用于与已选择的设备配对、同步歌单和接续播放。</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
EOF
plutil -lint "$app/Contents/Info.plist"
codesign --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
zipfile="$artifact/LxMine-$version-Mac-$arch.zip"
ditto -c -k --keepParent --norsrc "$app" "$zipfile"
unzip -tq "$zipfile"
unzip -Z1 "$zipfile" > "$work/assets"
if grep -Ei '(^|/)(sources/|音源/|dev-source\.js$|lx-sources-default\.json$|private-test-sources\.json$)' "$work/assets"; then
  echo "检测到禁止打包的资产" >&2
  exit 1
fi

ditto -x -k "$zipfile" "$artifact"
codesign --verify --deep --strict "$artifact/LxMine.app"
./verify-assets.sh "$artifact/LxMine.app"
echo "BadSources = 0"
shasum -a 256 "$zipfile"
echo "$artifact/LxMine.app"
