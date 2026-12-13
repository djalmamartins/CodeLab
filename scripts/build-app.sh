#!/bin/bash
# Gera dist/CodeLab.app (assinatura ad-hoc, para uso local).
# Requer macOS 26 e Xcode 26 (Swift 6.2).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="2.0.0"
APP="dist/CodeLab.app"

swift build -c release --product CodeLab
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/CodeLab" "$APP/Contents/MacOS/CodeLab"

# Ambiente Docker vai dentro do app, sem arquivos gerados nem .env.
rsync -a --exclude '.env' --exclude 'generated/*/*' environment/ "$APP/Contents/Resources/environment/"
for dir in sites certs logs; do mkdir -p "$APP/Contents/Resources/environment/generated/$dir"; done

# Ícone da v2 a partir de assets/brand/codelab2-icon.svg (melhor esforço: sem ele o app usa o ícone genérico).
ICON_LINE=""
TMP="$(mktemp -d)"
if qlmanage -t -s 1024 -o "$TMP" assets/brand/codelab2-icon.svg >/dev/null 2>&1 && [ -f "$TMP/codelab2-icon.svg.png" ]; then
  ICONSET="$TMP/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z $size $size "$TMP/codelab2-icon.svg.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$TMP/codelab2-icon.svg.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  if iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null; then
    ICON_LINE="<key>CFBundleIconFile</key><string>AppIcon</string>"
  fi
fi
rm -rf "$TMP"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>CodeLab</string>
  <key>CFBundleDisplayName</key><string>CodeLab</string>
  <key>CFBundleIdentifier</key><string>com.djalmamartins.codelab</string>
  <key>CFBundleExecutable</key><string>CodeLab</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  ${ICON_LINE}
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Pronto: $APP"
echo "Para instalar: mv $APP /Applications/"
