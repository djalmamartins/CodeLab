# Roadmap

## 0.1 — Foundation

- SwiftUI shell
- environment scanner
- XAMPP detection
- `.lab` and `_db` defaults
- project preview
- documentation

## 0.2 — Project Engine

- persistent project registry
- create/import/edit project
- filesystem scaffolding
- `/public` document root support
- template engine
- Git initialization
- `.env` generation

## 0.3 — HTTPS + Apache

- mkcert integration
- certificate inventory
- Apache vhost generator
- HTTP → HTTPS
- `httpd -t` validation
- automatic backup/rollback

## 0.4 — Local DNS

- dnsmasq detection/install guidance
- `*.lab -> 127.0.0.1`
- resolver configuration
- subdomains without `/etc/hosts` entries

## 0.5 — Database

- MariaDB status
- `{project}_db`
- per-project DB user
- generated password storage in Keychain
- create/drop/import/export
- phpMyAdmin launcher

## 0.6 — Developer Tools

- Git status
- Composer install/update
- Node/NPM detection and scripts
- Xdebug diagnostics
- VS Code / Terminal / Finder launchers

## 0.7 — Operations

- service controls
- Apache/PHP/CodeLab logs
- port diagnostics (80/443/3306)
- health checks and repair workflows

## 1.0

- signed macOS `.app`
- privileged helper
- installer/onboarding
- robust rollback
- tests for protected operations
- complete user documentation
