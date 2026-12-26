#!/bin/bash
# Publica uma versão nova do CodeLab: troca o número, compila, assina, gera o DMG
# e cria a release no GitHub. Os apps instalados veem a versão nova e oferecem "Atualizar".
#
# Uso (no Mac, na branch main, sem alterações pendentes):
#   ./scripts/release.sh 2.1.0 notas.md     # notas em Markdown, aparecem no app
#   ./scripts/release.sh 2.1.0              # notas geradas a partir dos commits
#
# Requer: Xcode 26, gh logado (gh auth login) e a identidade "CodeLab Local"
# (scripts/create-signing-identity.sh). Sem ela, a atualização é recusada pelos apps instalados.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
NOTES_FILE="${2:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Uso: $0 <versão, ex. 2.1.0> [notas.md]"; exit 1; }
TAG="v$VERSION"
VERSION_FILE="Sources/CodeLabCore/Version.swift"
CURRENT="$(sed -n 's/.*current = "\(.*\)".*/\1/p' "$VERSION_FILE")"

command -v gh >/dev/null || { echo "Instale e faça login no gh: brew install gh && gh auth login"; exit 1; }
command -v go >/dev/null || [ -x /opt/homebrew/bin/go ] || [ -x /usr/local/go/bin/go ] || [ -x /usr/local/bin/go ] \
  || { echo "Falta o Go (acesso remoto): brew install go"; exit 1; }
security find-identity -v -p codesigning 2>/dev/null | grep -q '"CodeLab Local"' \
  || { echo "Falta a identidade \"CodeLab Local\". Rode ./scripts/create-signing-identity.sh"; exit 1; }
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || { echo "Publique a partir da branch main."; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Há alterações não commitadas. Commit ou descarte antes."; exit 1; }
git fetch -q origin main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "A main local não está igual à do GitHub (git pull / git push)."; exit 1; }
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && { echo "A tag $TAG já existe."; exit 1; }
# A versão nova precisa ser maior que a atual, senão os apps não a oferecem.
if [ "$(printf '%s\n%s\n' "$CURRENT" "$VERSION" | sort -V | tail -1)" != "$VERSION" ] || [ "$CURRENT" = "$VERSION" ]; then
  echo "A versão $VERSION precisa ser maior que a atual ($CURRENT)."; exit 1
fi

# Notas: arquivo dado ou lista dos commits desde a última tag.
NOTES="$(mktemp)"
trap 'rm -f "$NOTES"' EXIT
if [ -n "$NOTES_FILE" ]; then
  cp "$NOTES_FILE" "$NOTES"
else
  LAST_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"
  { echo "Novidades:"; git log --no-merges --format='- %s' ${LAST_TAG:+"$LAST_TAG"..HEAD}; } > "$NOTES"
fi

echo "==> Versão $CURRENT → $VERSION"
sed -i '' "s/current = \"$CURRENT\"/current = \"$VERSION\"/" "$VERSION_FILE"

echo "==> Compilando, assinando e gerando o DMG"
if ! ./scripts/make-dmg.sh; then
  git checkout -- "$VERSION_FILE"
  echo "Falhou ao gerar o DMG; a versão voltou para $CURRENT."; exit 1
fi
DMG="dist/CodeLab-$VERSION.dmg"
APP_VERSION="$(defaults read "$PWD/dist/CodeLab.app/Contents/Info" CFBundleShortVersionString)"
[ "$APP_VERSION" = "$VERSION" ] || { echo "O app saiu com a versão $APP_VERSION, esperava $VERSION."; exit 1; }

echo "==> Commit, tag e push"
git add "$VERSION_FILE"
git commit -q -m "CodeLab $VERSION"
git tag -a "$TAG" -m "CodeLab $VERSION"
git push -q origin main "$TAG"

echo "==> Criando a release no GitHub"
gh release create "$TAG" "$DMG" --title "CodeLab $VERSION" --notes-file "$NOTES"

echo "Publicado: CodeLab $VERSION. Os apps abertos oferecem a atualização em até 6 horas (ou em Procurar atualizações…)."
