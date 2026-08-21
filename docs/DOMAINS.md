# CodeLab Domains

## Canonical rule

Every CodeLab project uses `www` as its canonical local URL.

Example:

- Base identity: `organic.lab`
- Canonical URL: `https://www.organic.lab`
- Bare HTTP/HTTPS: redirects to `https://www.organic.lab`

## Subdomains

A project may register first-level labels such as:

- `api` → `https://api.organic.lab`
- `admin` → `https://admin.organic.lab`
- `docs` → `https://docs.organic.lab`

`www` is reserved and cannot be entered as a custom subdomain.

## DNS

dnsmasq already resolves `*.lab` to `127.0.0.1`; CodeLab does not need to edit `/etc/hosts` for individual subdomains.

## TLS

CodeLab's mkcert certificate contains the base domain, canonical www name and wildcard name:

`organic.lab`, `www.organic.lab`, `*.organic.lab`

## Apache

Only custom subdomains registered in `.codelab.json` are emitted as `ServerAlias` values. This keeps the project configuration explicit even though DNS itself is wildcard-based.
