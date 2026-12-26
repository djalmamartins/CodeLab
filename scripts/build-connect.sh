#!/bin/bash
# Gera o CodeLab Connect para Windows (dist/connect/). Roda no Mac, no Linux ou no Windows (Git Bash),
# só precisa do Go 1.27+. Sem cgo: compila de qualquer sistema para o Windows.
#
#   ./scripts/build-connect.sh            # versão = CodeLab atual
#   ./scripts/build-connect.sh 1.0.1      # versão escolhida
set -euo pipefail
cd "$(dirname "$0")/../connect"

VERSION="${1:-$(sed -n 's/.*current = "\(.*\)".*/\1/p' ../Sources/CodeLabCore/Version.swift)}"
OUT="../dist/connect"
mkdir -p "$OUT"

# Ícone e manifesto do .exe (assets/icon.png → rsrc_windows_*.syso). Só refaz se o go-winres existir.
if command -v go-winres >/dev/null; then
  go-winres make --in winres/winres.json --arch amd64,arm64 \
    --file-version "$VERSION.0" --product-version "$VERSION.0"
fi

for ARCH in amd64 arm64; do
  NAME="CodeLabConnect-$VERSION-windows-$ARCH.exe"
  CGO_ENABLED=0 GOOS=windows GOARCH=$ARCH go build -trimpath \
    -ldflags "-s -w -H windowsgui -X main.Version=$VERSION" -o "$OUT/$NAME" .
  echo "Pronto: dist/connect/$NAME"
done
