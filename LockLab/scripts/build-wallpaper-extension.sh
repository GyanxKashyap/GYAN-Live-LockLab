#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SIGN_IDENTITY=-
SRC="$ROOT/Provider"
OUT="$HOME/Library/Developer/GYANLiveLockLab/LockLabProvider.appex"
TYPECHECK=0
DIAGNOSTIC=0
CUSTOM_OUT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --output) OUT="$2"; CUSTOM_OUT=1; shift 2 ;;
    --typecheck) TYPECHECK=1; shift ;;
    --diagnostic-entry) DIAGNOSTIC=1; shift ;;
    *) echo "Unsupported argument: $1" >&2; exit 2 ;;
  esac
done
if [ "$DIAGNOSTIC" = 1 ] && [ "$CUSTOM_OUT" = 0 ]; then
  OUT="$HOME/Library/Developer/GYANLiveLockLab/LockLabDiagnostics.bundle"
fi
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
TARGET=arm64-apple-macos26.0
WORK="$(mktemp -d /tmp/locklab-provider.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
SOURCES=()
while IFS= read -r file; do SOURCES+=("$file"); done < <(find "$SRC" -maxdepth 1 -name '*.swift' | sort)
FLAGS=(-swift-version 6 -strict-concurrency=complete -target "$TARGET" -sdk "$SDK" -import-objc-header "$SRC/PrivateWallpaper.h" -parse-as-library)
if [ "$DIAGNOSTIC" = 1 ]; then
  FLAGS+=(-D GW_DIAGNOSTIC_ENTRY)
else
  FLAGS+=(-application-extension)
fi
if [ "$TYPECHECK" = 1 ]; then
  swiftc "${FLAGS[@]}" -typecheck "${SOURCES[@]}"
  exit 0
fi
if [ "$DIAGNOSTIC" = 0 ]; then FLAGS+=(-Xlinker -e -Xlinker _NSExtensionMain); fi
clang -fobjc-arc -target "$TARGET" -isysroot "$SDK" -c "$SRC/PrivateWallpaper.m" -o "$WORK/private.o"
swiftc "${FLAGS[@]}" -O -module-name LockLabProvider "${SOURCES[@]}" "$WORK/private.o" \
  -framework AppKit -framework AVFoundation -framework CoreMedia -framework CoreImage -framework QuartzCore \
  -framework ExtensionFoundation -framework IOSurface -framework Security -o "$WORK/LockLabProvider"
# Match Xcode's extension product bootstrap. A valid codec/XPC diagnostic executable
# is insufficient: the actual LC_MAIN must enter Foundation before Swift $main.
if [ "$DIAGNOSTIC" = 0 ]; then
  python3 - "$WORK/LockLabProvider" <<'PYENTRY'
import struct,subprocess,sys,re
binary=sys.argv[1];data=open(binary,'rb').read()
assert struct.unpack_from('<I',data)[0]==0xfeedfacf
ncmds=struct.unpack_from('<I',data,16)[0];cursor=32;entry=None;text_base=None;swift_entry=False
for _ in range(ncmds):
 cmd,size=struct.unpack_from('<II',data,cursor)
 if cmd==0x80000028:entry=struct.unpack_from('<Q',data,cursor+8)[0]
 if cmd==0x19:
  name=data[cursor+8:cursor+24].split(b'\0')[0]
  if name==b'__TEXT':text_base=struct.unpack_from('<Q',data,cursor+24)[0]
  sections=struct.unpack_from('<I',data,cursor+64)[0]
  for i in range(sections):
   section=cursor+72+i*80
   if data[section:section+16].split(b'\0')[0]==b'__swift5_entry':swift_entry=True
 cursor+=size
assert entry is not None and text_base is not None and swift_entry
indirect=subprocess.check_output(['otool','-Iv',binary],text=True)
addresses={int(m.group(1),16) for m in re.finditer(r'(0x[0-9a-fA-F]+)\s+\d+\s+_NSExtensionMain(?:\s|$)',indirect)}
assert text_base+entry in addresses, 'LC_MAIN does not target Foundation _NSExtensionMain stub'
symbols=subprocess.check_output(['nm','-n',binary],text=True)
assert re.search(r'\bT _main$',symbols,re.M), 'Swift main for ExtensionFoundation reentry was discarded'
print('Verified production LC_MAIN -> _NSExtensionMain, retained Swift _main and __swift5_entry')
PYENTRY
fi
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources/ThirdParty"
cp "$WORK/LockLabProvider" "$OUT/Contents/MacOS/LockLabProvider"
cp "$SRC/Info.plist" "$OUT/Contents/Info.plist"
if [ "$DIAGNOSTIC" = 1 ]; then
  /usr/libexec/PlistBuddy -c "Delete :EXAppExtensionAttributes" "$OUT/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundlePackageType BNDL" "$OUT/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName LockLabDiagnostics" "$OUT/Contents/Info.plist"
fi
if [ -n "${GW_VERSION:-}" ]; then /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $GW_VERSION" "$OUT/Contents/Info.plist"; fi
if [ -n "${GW_BUILD_NUMBER:-}" ]; then /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $GW_BUILD_NUMBER" "$OUT/Contents/Info.plist"; fi
cp "$SRC/ThirdParty/Phosphene-LICENSE.txt" "$OUT/Contents/Resources/ThirdParty/"
cp "$ROOT/LICENSE" "$OUT/Contents/Resources/ThirdParty/Glimmer-LICENSE.txt"
cp "$SRC/ThirdParty/NOTICE.md" "$OUT/Contents/Resources/ThirdParty/"
cp "$ROOT/out/Dusk.mov" "$OUT/Contents/Resources/"
cp "$ROOT/../Packaging/AppIcon-1024.png" "$OUT/Contents/Resources/thumbnail.png"
xattr -cr "$OUT"
codesign --force --sign "$SIGN_IDENTITY" --entitlements "$SRC/Extension.entitlements" "$OUT"
codesign --verify --strict --verbose=2 "$OUT"
printf 'Built experimental native wallpaper extension: %s\n' "$OUT"
