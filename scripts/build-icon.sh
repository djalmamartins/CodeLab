#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SVG="$ROOT/Sources/CodeLab/Resources/Brand/codelab-mark.svg"
OUT="${1:-$ROOT/dist/CodeLab.icns}"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Icon generation requires macOS."
  exit 2
fi

command -v qlmanage >/dev/null
command -v sips >/dev/null
command -v iconutil >/dev/null

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$(dirname "$OUT")"
qlmanage -t -s 1024 -o "$TMP" "$SVG" >/dev/null 2>&1

PNG="$TMP/$(basename "$SVG").png"
if [[ ! -f "$PNG" ]]; then
  PNG="$(find "$TMP" -maxdepth 1 -name '*.png' | head -n 1)"
fi

if [[ -z "${PNG:-}" || ! -f "$PNG" ]]; then
  echo "Could not render $SVG to PNG."
  exit 3
fi

ICONSET="$TMP/CodeLab.iconset"
mkdir -p "$ICONSET"

make_icon() {
  local px="$1"
  local file="$2"
  sips -z "$px" "$px" "$PNG" --out "$ICONSET/$file" >/dev/null
}

make_icon 16   icon_16x16.png
make_icon 32   icon_16x16@2x.png
make_icon 32   icon_32x32.png
make_icon 64   icon_32x32@2x.png
make_icon 128  icon_128x128.png
make_icon 256  icon_128x128@2x.png
make_icon 256  icon_256x256.png
make_icon 512  icon_256x256@2x.png
make_icon 512  icon_512x512.png
make_icon 1024 icon_512x512@2x.png

iconutil -c icns "$ICONSET" -o "$OUT"
echo "✓ $OUT"
