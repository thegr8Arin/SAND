#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist .build
work="$(mktemp -d "${TMPDIR:-/tmp}/SAND-package.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
swift build -c release --arch arm64
products="$(swift build -c release --arch arm64 --show-bin-path)"
app="$work/root/SAND.app"
resources="$app/Contents/Resources"
mkdir -p "$resources" "$app/Contents/MacOS" "$work/SAND.iconset"
cp scripts/Info.plist "$app/Contents/"
cp "$products/SAND" "$app/Contents/MacOS/SAND"
ditto "$products/SAND_SAND.bundle" "$resources/SAND_SAND.bundle"
ditto ThirdParty "$resources/ThirdParty"
cp LICENSE "$resources/ThirdParty/SAND-LICENSE"
xcrun swift scripts/Icon.swift "$work/SAND.iconset"
iconutil -c icns "$work/SAND.iconset" -o "$resources/SAND.icns"
plutil -lint "$app/Contents/Info.plist"
xattr -cr "$app"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --deep "$app"
pkgbuild --analyze --root "$work/root" "$work/components.plist"
plutil -p "$work/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$work/components.plist"
pkgbuild --root "$work/root" --component-plist "$work/components.plist" --install-location /Applications \
    --identifier io.github.thegr8arin.SAND.installer --version "$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)" "$work/payload.pkg"
productbuild --package "$work/payload.pkg" "$work/SAND-local.pkg"
pkgutil --expand-full "$work/SAND-local.pkg" "$work/expanded"
installed="$(find "$work/expanded" -type d -name SAND.app -print -quit)"
test -n "$installed"
codesign --verify --deep --strict "$installed"
cmp "$app/Contents/MacOS/SAND" "$installed/Contents/MacOS/SAND"
mv "$work/SAND-local.pkg" dist/
(cd dist && shasum -a 256 SAND-local.pkg > SHA256SUMS)
echo "Ad hoc app signature and unsigned installer."
