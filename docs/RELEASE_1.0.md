# CodeLab 1.0.0

CodeLab 1.0.0 is the first stable release of the native macOS local-development manager for XAMPP.

## Included

- project discovery and integration;
- `www.<project>.lab` domains;
- project subdomains;
- mkcert HTTPS;
- MariaDB database association;
- Git integration;
- real DocumentRoot detection;
- safe `.htaccess` defaults;
- Project Doctor;
- Protected Repair;
- configuration Backup / Restore;
- live Apache and MariaDB status;
- Finder, browser, Terminal and VS Code project actions;
- native macOS application packaging;
- DMG generation.

## Deferred beyond 1.0

Interactive Services control and LAN Network Mode remain intentionally deferred.

## Build

```bash
./scripts/release-preflight.sh
./scripts/build-dmg.sh
```

Local builds use ad-hoc signing if no Developer ID identity is supplied.

## Public signed release

```bash
export CODELAB_SIGN_IDENTITY="Developer ID Application: ..."
./scripts/release-preflight.sh
./scripts/build-dmg.sh
```

Then:

```bash
export CODELAB_NOTARY_PROFILE="codelab-notary"
./scripts/notarize.sh
```

A build intended for public distribution should only be published after Developer ID signing and Apple notarization succeed.
