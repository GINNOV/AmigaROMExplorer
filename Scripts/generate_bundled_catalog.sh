#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT="$ROOT/AmigaROMExplorer/Resources"
MANIFEST="${MANIFEST_PATH:-$OUTPUT/manifest.tsv}"
DERIVED_DATA="${DERIVED_DATA_PATH:-$ROOT/build}"
APP="$DERIVED_DATA/Build/Products/Debug/AmigaROMExplorer.app/Contents/MacOS/AmigaROMExplorer"

if [[ ! -f "$MANIFEST" ]]; then
  echo "Error: Manifest not found at $MANIFEST" >&2
  exit 1
fi

mkdir -p "$OUTPUT"

xcodebuild \
  -project "$ROOT/AmigaROMExplorer.xcodeproj" \
  -scheme AmigaROMExplorer \
  -configuration Debug \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build -quiet

rm -rf "$OUTPUT/research"
MANIFEST_PATH="$MANIFEST" "$APP" --export-bundled-cache "$OUTPUT" --manifest "$MANIFEST"

FIRMWARE_ROOT="$(cd "$(dirname "$MANIFEST")" && pwd)"
CHECKSUMS="$OUTPUT/checksums.tsv"
ROM_FILES=$(find "$FIRMWARE_ROOT" -type f \( -iname '*.rom' -o -iname '*.bin' -o -iname '*.adf' \) ! -name '.*' | sort)

if [[ -n "$ROM_FILES" ]]; then
  {
    printf 'destination\tmd5\n'
    while IFS= read -r file; do
      rel="${file#$FIRMWARE_ROOT/}"
      md5=$(md5 -q "$file")
      printf '%s\t%s\n' "$rel" "$md5"
    done <<< "$ROM_FILES"
  } > "$CHECKSUMS"
else
  echo "No local ROM files found under $FIRMWARE_ROOT — keeping existing checksums.tsv."
fi

COUNT=$(find "$OUTPUT/research" -name '*.json' | wc -l | tr -d ' ')
CHECKSUM_COUNT=0
if [[ -f "$CHECKSUMS" ]]; then
  CHECKSUM_COUNT=$(($(wc -l < "$CHECKSUMS") - 1))
fi
echo "Bundled catalog ready: manifest.tsv + $COUNT research profiles + $CHECKSUM_COUNT checksums in $OUTPUT"