#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="CodeLab"
VERSION="0.9.18"
BUILD="918"
BUNDLE_ID="com.codelab.localdev"
MIN_MACOS="13.0"

BUILD_DIR="$ROOT/.build/release"
DIST_DIR="$ROOT/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "→ Building CodeLab $VERSION ($BUILD)"
swift build -c release --product CodeLab

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

cp "$BUILD_DIR/CodeLab" "$MACOS/CodeLab"
chmod +x "$MACOS/CodeLab"

RESOURCE_BUNDLE="$BUILD_DIR/CodeLab_CodeLab.bundle"
if [[ -d "$RESOURCE_BUNDLE" ]]; then
  cp -R "$RESOURCE_BUNDLE" "$RESOURCES/"
fi

# Build the official app icon from the packaged CodeLab mark.
if [[ "$(uname -s)" == "Darwin" ]]; then
  "$ROOT/scripts/build-icon.sh" "$RESOURCES/CodeLab.icns"
fi

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleDisplayName</key><string>CodeLab</string>
    <key>CFBundleExecutable</key><string>CodeLab</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>CodeLab</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>CFBundleIconFile</key><string>CodeLab</string>
    <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

if command -v plutil >/dev/null; then
  plutil -lint "$CONTENTS/Info.plist"
fi

# Ad-hoc signing is only for local RC testing. Public 1.0 will require
# Developer ID signing and Apple notarization.
if [[ "$(uname -s)" == "Darwin" ]] && command -v codesign >/dev/null; then
  codesign --force --deep --sign - "$APP_DIR"
  codesign --verify --deep --strict "$APP_DIR"
fi

echo
echo "✓ $APP_DIR"
echo "Open with: open \"$APP_DIR\""
