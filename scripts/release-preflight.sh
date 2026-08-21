#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "CodeLab 0.9.20 Release Preflight"
echo "================================"

echo "→ Package description"
swift package describe >/dev/null

echo "→ Debug core build"
swift build --target CodeLabCore

echo "→ Release product build"
swift build -c release --product CodeLab

echo "→ Tests"
swift test

echo "→ Brand resources"
test -f Sources/CodeLab/Resources/Brand/codelab-logo.svg
test -f Sources/CodeLab/Resources/Brand/codelab-mark.svg

echo "→ Repository hygiene"
grep -Eq '^dist/$' .gitignore
grep -Eq '^\*\.dmg$' .gitignore

echo "→ Deferred modules hidden from primary navigation"
if grep -n 'primarySections' -A5 Sources/CodeLab/App/RootView.swift | grep -Eq '\.services|\.network'; then
  echo "✗ Services/Network unexpectedly visible in primary navigation."
  exit 1
fi

echo "→ Unsafe broad process commands"
if grep -RIn \
  --exclude-dir=.build \
  --exclude-dir=.git \
  --exclude='*.md' \
  -E 'killall[[:space:]]+(httpd|mysqld|mariadbd)|pkill[[:space:]].*(httpd|mysqld|mariadbd)' \
  Sources; then
  echo "✗ Unsafe broad process command found."
  exit 1
fi

echo "→ Native app bundle"
"$ROOT/scripts/build-app.sh"

test -x dist/CodeLab.app/Contents/MacOS/CodeLab
test -f dist/CodeLab.app/Contents/Info.plist
test -f dist/CodeLab.app/Contents/Resources/CodeLab.icns

if command -v plutil >/dev/null; then
  test "$(plutil -extract CFBundleShortVersionString raw dist/CodeLab.app/Contents/Info.plist)" = "0.9.20"
  test "$(plutil -extract CFBundleVersion raw dist/CodeLab.app/Contents/Info.plist)" = "920"
fi

echo
echo "✓ CodeLab 0.9.20 preflight passed"
echo "  App: $ROOT/dist/CodeLab.app"
echo "  Next: ./scripts/build-dmg.sh"
