#!/bin/sh
# Entrada dos containers de PHP do CodeLab.
# 1. Confia na autoridade certificadora local (mkcert), que o app copia para generated/ca.
# 2. Leva 127.0.0.1:80 e :443 do container ao Apache do CodeLab: os domínios .lab apontam para 127.0.0.1,
#    então um projeto consegue chamar outro (https://erp.cartilha.lab, por exemplo) de dentro do container.
set -e
if [ -f /codelab/ca/rootCA.pem ]; then
    cp /codelab/ca/rootCA.pem /usr/local/share/ca-certificates/codelab-local-ca.crt
    update-ca-certificates >/dev/null 2>&1 || true
fi
for port in 80 443; do
    socat "TCP-LISTEN:${port},bind=127.0.0.1,fork,reuseaddr" "TCP:httpd:${port}" 2>/dev/null &
done
exec docker-php-entrypoint "$@"
