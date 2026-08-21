# CodeLab 0.9.14 — Live Environment

## Runtime monitor

While the main CodeLab window is alive, Apache and MariaDB are polled every two seconds.

The Dashboard Environment Status no longer depends on pressing Check All to see changes in these services.

The live loop intentionally avoids re-running certificate inspection every two seconds.

## Subdomain update

When domains are saved, CodeLab now:

1. creates the existing safety snapshot;
2. normalizes the requested subdomains;
3. confirms/installs the mkcert CA and regenerates the wildcard project certificate;
4. writes the project-specific CodeLab Apache VirtualHost;
5. validates Apache syntax;
6. if XAMPP Apache is running, performs `apachectl -k graceful`;
7. makes a local TLS connection to the canonical host and every configured subdomain with `curl --resolve`;
8. writes project metadata only after the hosts validate.

A configured subdomain therefore is not shown as successfully applied when Apache/TLS routing is still broken.
