# CodeLab

**CodeLab** is a native macOS local-development manager for projects hosted with XAMPP.

Version: **1.0.0 Release Candidate**  
Platform: **macOS 13+**  
Runtime: **Swift / SwiftUI**

## What CodeLab manages

CodeLab is focused on the local project workflow:

- discovers projects under the configured XAMPP `htdocs`;
- integrates existing projects without replacing source code;
- creates `www.<project>.lab` development domains;
- supports project subdomains;
- creates and repairs mkcert HTTPS certificates;
- creates and associates MariaDB databases;
- initializes and inspects Git repositories;
- detects real project DocumentRoots;
- creates safe `.htaccess` defaults when needed;
- provides Project Doctor diagnostics and Protected Repair;
- creates configuration backups before risky managed changes;
- monitors Apache and MariaDB runtime state;
- opens projects in Finder, Terminal, VS Code or browser.

Interactive Services control and LAN Network Mode are intentionally deferred beyond 1.0.

## Requirements

- macOS 13 or newer
- XAMPP for macOS
- Homebrew recommended
- mkcert
- dnsmasq
- Git
- Visual Studio Code optional

## Development

```bash
cd ~/Documents/CodeLab
swift run CodeLab
```

For a clean build:

```bash
rm -rf .build
swift run CodeLab
```

## Release validation

Run the complete local release gate:

```bash
chmod +x scripts/*.sh
./scripts/release-preflight.sh
```

The preflight checks:

- package description;
- CodeLabCore debug build;
- production application build;
- complete Swift test suite;
- official brand resources;
- repository hygiene;
- hidden/deferred modules;
- unsafe process commands;
- native `CodeLab.app` creation;
- Info.plist metadata;
- app signature verification.

## Build the macOS application

```bash
./scripts/build-app.sh
```

Output:

```text
dist/CodeLab.app
```

## Build the DMG

```bash
./scripts/build-dmg.sh
```

Output:

```text
dist/CodeLab-1.0.0-RC.dmg
```

## Signing

Without a Developer ID certificate, CodeLab uses an ad-hoc signature for local testing.

For a public release, set a Developer ID identity:

```bash
export CODELAB_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
./scripts/build-app.sh
```

Public distribution additionally requires Apple notarization.

## Safety

CodeLab avoids broad process termination commands and verifies XAMPP ownership before any PID-scoped fallback operation.

Project source code and MariaDB data are not silently deleted by Repair or Backup/Restore.

See:

- `docs/INSTALLATION.md`
- `docs/UNINSTALL.md`
- `docs/SECURITY.md`
- `docs/RELEASE_CHECKLIST_1.0.md`
- `CHANGELOG.md`

## Repository

Generated application bundles and DMGs belong in `dist/` and are ignored by Git.
