#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PROFILE="${CODELAB_NOTARY_PROFILE:-}"
DMG="${1:-$ROOT/dist/CodeLab-1.0.0-RC.dmg}"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Notarization requires macOS."
  exit 2
fi

if [[ -z "$PROFILE" ]]; then
  echo "Set CODELAB_NOTARY_PROFILE to a keychain profile created with:"
  echo "  xcrun notarytool store-credentials <profile>"
  exit 3
fi

if [[ ! -f "$DMG" ]]; then
  echo "DMG not found: $DMG"
  exit 4
fi

echo "→ Submitting $(basename "$DMG") to Apple notarization"
xcrun notarytool submit "$DMG" \
  --keychain-profile "$PROFILE" \
  --wait

echo "→ Stapling notarization ticket"
xcrun stapler staple "$DMG"

echo "→ Validating staple"
xcrun stapler validate "$DMG"

echo "✓ Notarized: $DMG"
