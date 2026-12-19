#!/bin/bash
# Gera o instalador dist/CodeLab-<versão>.dmg: arraste o CodeLab para Aplicativos.
# Uso: ./scripts/make-dmg.sh            (compila e assina o app antes)
#      ./scripts/make-dmg.sh --no-build (usa o dist/CodeLab.app que já existe)
set -euo pipefail
cd "$(dirname "$0")/.."

# Versão: Sources/CodeLabCore/Version.swift (ou CODELAB_VERSION para testar).
VERSION="${CODELAB_VERSION:-$(sed -n 's/.*current = "\(.*\)".*/\1/p' Sources/CodeLabCore/Version.swift)}"
APP="dist/CodeLab.app"
DMG="dist/CodeLab-${VERSION}.dmg"

if [ "${1:-}" != "--no-build" ]; then
  CODELAB_VERSION="$VERSION" ./scripts/build-app.sh
fi
[ -d "$APP" ] || { echo "Não achei $APP. Rode sem --no-build."; exit 1; }
codesign --verify --deep --strict "$APP"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Aplicativos"
cat > "$STAGE/LEIA-ME.txt" <<TXT
CodeLab ${VERSION}

1. Arraste o CodeLab para a pasta Aplicativos.
2. Abra o CodeLab. A tela "Preparar este Mac" confere Docker, mkcert e Git
   e instala o que faltar, com a sua permissão.
3. Linha de comando (opcional):
   sudo ln -sf /Applications/CodeLab.app/Contents/MacOS/codelab-cli /usr/local/bin/codelab-cli
TXT

rm -f "$DMG"
hdiutil create -volname "CodeLab ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

IDENTITY="${CODELAB_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && security find-identity -v -p codesigning 2>/dev/null | grep -q '"CodeLab Local"'; then
  IDENTITY="CodeLab Local"
fi
if [ -n "$IDENTITY" ]; then
  codesign --force --sign "$IDENTITY" "$DMG"
fi
hdiutil verify "$DMG" >/dev/null
echo "Instalador pronto: $DMG"
