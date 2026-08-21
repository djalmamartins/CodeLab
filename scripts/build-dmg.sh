#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="0.9.18"
APP="$ROOT/dist/CodeLab.app"
DMG="$ROOT/dist/CodeLab-$VERSION.dmg"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "DMG generation requires macOS."
  exit 2
fi

if [[ ! -d "$APP" ]]; then
  "$ROOT/scripts/build-app.sh"
fi

rm -f "$DMG"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cp -R "$APP" "$STAGE/CodeLab.app"
ln -s /Applications "$STAGE/Applications"

hdiutil create \
  -volname "CodeLab $VERSION" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG"

echo "✓ $DMG"
