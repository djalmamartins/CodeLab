FROM alpine:3.22
RUN apk add --no-cache dnsmasq
# Responde *.lab com 127.0.0.1 e não encaminha nenhuma outra consulta.
CMD ["dnsmasq", "--keep-in-foreground", "--no-resolv", "--no-hosts", "--log-facility=-", "--address=/lab/127.0.0.1", "--address=/lab/::1"]
