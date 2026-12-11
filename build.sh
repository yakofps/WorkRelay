#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=WorkRelay.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/RelayCatalog.tsv "$app/Contents/Resources/"
cp Integrations/workrelay_mcp.py "$app/Contents/Resources/"
if [ -f Resources/WorkRelayTuxedo.png ]; then
    cp Resources/WorkRelayTuxedo.png "$app/Contents/Resources/"
fi
MACOSX_DEPLOYMENT_TARGET=15.0 xcrun swiftc -parse-as-library Sources/*.swift -o "$app/Contents/MacOS/WorkRelay"
scratch="$(mktemp -d)"
trap 'for f in "$scratch/cat.iconset/"*.png; do [ ! -f "$f" ] || rm -- "$f"; done; rmdir "$scratch/cat.iconset" "$scratch" 2>/dev/null || true' EXIT
mkdir "$scratch/cat.iconset"
for n in 16 32 128 256 512; do
    "$app/Contents/MacOS/WorkRelay" --render-icon "$n" "$scratch/cat.iconset/icon_${n}x${n}.png"
    "$app/Contents/MacOS/WorkRelay" --render-icon "$((n*2))" "$scratch/cat.iconset/icon_${n}x${n}@2x.png"
done
iconutil -c icns "$scratch/cat.iconset" -o "$app/Contents/Resources/WorkRelay.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/WorkRelay" --self-test
