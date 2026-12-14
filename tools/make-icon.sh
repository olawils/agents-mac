#!/bin/bash
# Regenerates the app icon set from make-icon.swift.
set -euo pipefail
cd "$(dirname "$0")"
OUT=../Sources/Agents/Assets.xcassets/AppIcon.appiconset
TMP=$(mktemp -d)
swift make-icon.swift "$TMP/icon.png"
for s in 16 32 128 256 512; do
  sips -s format png -z $s $s "$TMP/icon.png" --out "$OUT/icon_${s}.png" >/dev/null
  d=$((s*2)); sips -s format png -z $d $d "$TMP/icon.png" --out "$OUT/icon_${s}@2x.png" >/dev/null
done
cat > "$OUT/Contents.json" <<JSON
{ "images" : [
$(for s in 16 32 128 256 512; do printf '  { "idiom":"mac","size":"%sx%s","scale":"1x","filename":"icon_%s.png" },\n  { "idiom":"mac","size":"%sx%s","scale":"2x","filename":"icon_%s@2x.png" },\n' $s $s $s $s $s $s; done | sed '$ s/,$//')
], "info" : { "author":"xcode","version":1 } }
JSON
echo "icon set written to $OUT"
