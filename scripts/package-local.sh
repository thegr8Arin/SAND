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
mkdir -p "$app/Contents/Frameworks"
ditto --noextattr --norsrc "$products/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
if ! otool -l "$app/Contents/MacOS/SAND" | grep -F 'path @executable_path/../Frameworks ' >/dev/null; then
    install_name_tool -add_rpath '@executable_path/../Frameworks' "$app/Contents/MacOS/SAND"
fi
ditto "$products/SAND_SAND.bundle" "$resources/SAND_SAND.bundle"
ditto ThirdParty "$resources/ThirdParty"
cp LICENSE "$resources/ThirdParty/SAND-LICENSE"
xcrun swift scripts/Icon.swift "$work/SAND.iconset"
iconutil -c icns "$work/SAND.iconset" -o "$resources/SAND.icns"
plutil -lint "$app/Contents/Info.plist"
xattr -cr "$app"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --deep "$app"
# The app and its embedded helpers always upgrade as one unit.
cat >"$work/components.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><array><dict>
    <key>RootRelativeBundlePath</key><string>SAND.app</string>
    <key>BundleIsRelocatable</key><false/>
    <key>BundleIsVersionChecked</key><true/>
    <key>BundleOverwriteAction</key><string>upgrade</string>
    <key>BundleHasStrictIdentifier</key><true/>
</dict></array></plist>
PLIST
version="$(plutil -extract CFBundleShortVersionString raw scripts/Info.plist)"
minimum="$(plutil -extract LSMinimumSystemVersion raw scripts/Info.plist)"
identifier="$(plutil -extract CFBundleIdentifier raw scripts/Info.plist)"
pkgbuild --root "$work/root" --component-plist "$work/components.plist" --install-location /Applications \
    --identifier "$identifier.installer" --version "$version" "$work/payload.pkg"

# Keep only local presentation resources in the installer. Nothing runs at install time.
mkdir "$work/presentation"
for page in Welcome.rtf Finish.rtf; do
    sed -e "s/@VERSION@/$version/g" -e "s/@MIN_OS@/$minimum/g" \
        "scripts/Installer/$page" > "$work/presentation/$page"
done
xcrun swift scripts/Installer/Sidebar.swift "$work/presentation/Sidebar.tiff"
sed -e "s/@VERSION@/$version/g" -e "s/@MIN_OS@/$minimum/g" -e "s/@APP_ID@/$identifier/g" \
    scripts/Installer/Distribution.xml > "$work/Distribution.xml"
productbuild --distribution "$work/Distribution.xml" --package-path "$work" \
    --resources "$work/presentation" "$work/SAND-local.pkg"
pkgutil --expand-full "$work/SAND-local.pkg" "$work/expanded"
installed="$(find "$work/expanded" -type d -name SAND.app -print -quit)"
test -n "$installed"
codesign --verify --deep --strict "$installed"
cmp "$app/Contents/MacOS/SAND" "$installed/Contents/MacOS/SAND"
mv "$work/SAND-local.pkg" dist/
(cd dist && shasum -a 256 SAND-local.pkg > SHA256SUMS)
echo "Ad hoc app signature and unsigned installer."
