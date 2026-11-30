#!/bin/zsh
# Regénère Platine/Resources/AppIcon.icns à partir de tools/make-icon.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
swift tools/make-icon.swift "$TMP/icon.png"
SET="$TMP/AppIcon.iconset"; mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Platine/Resources/AppIcon.icns
cp "$TMP/icon.png" docs/icon.png 2>/dev/null || true
rm -rf "$TMP"
echo "OK : Platine/Resources/AppIcon.icns"
