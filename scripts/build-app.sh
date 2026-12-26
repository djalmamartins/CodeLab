#!/bin/bash
# Gera dist/CodeLab.app com o app e a linha de comando (codelab-cli).
# Requer macOS 26, Xcode 26 (Swift 6.2) e Go (brew install go).
set -euo pipefail
cd "$(dirname "$0")/.."

# Versão: Sources/CodeLabCore/Version.swift (ou CODELAB_VERSION para testar).
VERSION="${CODELAB_VERSION:-$(sed -n 's/.*current = "\(.*\)".*/\1/p' Sources/CodeLabCore/Version.swift)}"
APP="dist/CodeLab.app"

swift build -c release --product CodeLab
swift build -c release --product codelab-cli
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/CodeLab" "$APP/Contents/MacOS/CodeLab"
# Linha de comando junto do app: /Applications/CodeLab.app/Contents/MacOS/codelab-cli
cp "$BIN/codelab-cli" "$APP/Contents/MacOS/codelab-cli"

# Acesso remoto: auxiliar em Go com o Tailscale embutido (connect/cmd/codelab-remote).
GO="$(command -v go || true)"
for candidate in /opt/homebrew/bin/go /usr/local/go/bin/go /usr/local/bin/go; do
  [ -n "$GO" ] || { [ -x "$candidate" ] && GO="$candidate"; } || true
done
[ -n "$GO" ] || { echo "Falta o Go para compilar o acesso remoto: brew install go"; exit 1; }
(cd connect && CGO_ENABLED=0 "$GO" build -trimpath -ldflags "-s -w" -o "../$APP/Contents/MacOS/codelab-remote" ./cmd/codelab-remote)

# Ambiente Docker vai dentro do app, sem arquivos gerados nem .env.
rsync -a --exclude '.env' --exclude 'generated/*/*' environment/ "$APP/Contents/Resources/environment/"
for dir in sites certs logs; do mkdir -p "$APP/Contents/Resources/environment/generated/$dir"; done

# Ícone da v2 (assets/brand/codelab2-icon.png, gerado de codelab2-icon.svg).
ICON_LINE=""
TMP="$(mktemp -d)"
SRC="assets/brand/codelab2-icon.png"
ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size "$SRC" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$SRC" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
if iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null; then
  ICON_LINE="<key>CFBundleIconFile</key><string>AppIcon</string>"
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
  <key>NSRemovableVolumesUsageDescription</key><string>O CodeLab lê as pastas dos seus projetos para mostrar os arquivos e criar os sites.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>O CodeLab lê as pastas dos seus projetos para mostrar os arquivos e criar os sites.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>O CodeLab lê as pastas dos seus projetos para mostrar os arquivos e criar os sites.</string>
  <key>NSDesktopFolderUsageDescription</key><string>O CodeLab lê as pastas dos seus projetos para mostrar os arquivos e criar os sites.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>O CodeLab lê as pastas dos seus projetos para mostrar os arquivos e criar os sites.</string>
  <key>NSLocalNetworkUsageDescription</key><string>O CodeLab mostra os projetos que você liberar para outros computadores da sua rede (CodeLab Connect).</string>
  <key>NSBonjourServices</key><array><string>_codelab._tcp</string></array>
  <key>NSAppleEventsUsageDescription</key><string>O CodeLab abre o Terminal e o editor nas pastas dos projetos.</string>
  ${ICON_LINE}
</dict>
</plist>
PLIST

# Assinatura: use uma identidade estável para o macOS lembrar as permissões entre builds.
# Ordem: CODELAB_SIGN_IDENTITY > "CodeLab Local" (scripts/create-signing-identity.sh) > Apple Development > ad-hoc.
IDENTITY="${CODELAB_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  if echo "$IDENTITIES" | grep -q '"CodeLab Local"'; then
    IDENTITY="CodeLab Local"
  elif echo "$IDENTITIES" | grep -q '"Apple Development'; then
    IDENTITY="$(echo "$IDENTITIES" | grep -o '"Apple Development[^"]*"' | head -1 | tr -d '"')"
  fi
fi
if [ -n "$IDENTITY" ]; then
  codesign --force --options runtime --sign "$IDENTITY" "$APP/Contents/MacOS/codelab-cli"
  codesign --force --options runtime --sign "$IDENTITY" "$APP/Contents/MacOS/codelab-remote"
  codesign --force --deep --options runtime --sign "$IDENTITY" "$APP"
  echo "Assinado com: $IDENTITY"
else
  codesign --force --sign - "$APP/Contents/MacOS/codelab-cli"
  codesign --force --sign - "$APP/Contents/MacOS/codelab-remote"
  codesign --force --deep --sign - "$APP"
  echo "Aviso: assinatura ad-hoc. O macOS vai pedir as permissões de novo a cada build."
  echo "Para evitar, rode uma vez: ./scripts/create-signing-identity.sh"
fi
echo "Pronto: $APP"
echo "Para instalar: mv $APP /Applications/"
