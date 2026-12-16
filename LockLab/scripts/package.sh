#!/bin/bash
set -euo pipefail
export DEVELOPER_DIR=/Library/Developer/CommandLineTools
LAB="$HOME/Library/Developer/GYANLiveLockLab"
DEST="$HOME/Applications/GYAN Live LockLab.app"
mkdir -p "$LAB" "$HOME/Applications"
stage="$(mktemp -d "$LAB/package.XXXXXX")"
app="$stage/GYAN Live LockLab.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/PlugIns" "$stage/AppIcon.iconset"
cp Packaging/Info.plist "$contents/"
cp .build/release/GYANLive "$contents/MacOS/GYANLiveLockLab"
cp LockLab/out/Dusk.mov "$contents/Resources/"
ditto "$LAB/LockLabProvider.appex" "$contents/PlugIns/LockLabProvider.appex"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Packaging/AppIcon-1024.png --out "$stage/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size*2))
    sips -z "$double" "$double" Packaging/AppIcon-1024.png --out "$stage/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$stage/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
xattr -cr "$app"
codesign --force --sign - --options runtime --entitlements Packaging/GYANLive.entitlements "$app"
codesign --verify --strict --deep "$app"
if [[ -e "$DEST" || -L "$DEST" ]]; then
    [[ ! -L "$DEST" && "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$DEST/Contents/Info.plist")" == com.gyan.GYANLiveLockLab ]]
    mv "$DEST" "$stage/Previous.build"
fi
mv "$app" "$DEST"
codesign --verify --strict --deep "$DEST"
echo "Verified $DEST"
