# CodeLab 0.9.18 — Release Candidate Preparation

0.9.18 freezes the feature scope and prepares CodeLab for a native macOS release candidate.

## Scope frozen for 1.0

Included:
- project discovery and integration;
- `.lab` domains and subdomains;
- HTTPS/mkcert;
- database association;
- Git;
- Doctor / Protected Repair;
- Backup / Restore;
- live read-only runtime status;
- native macOS app packaging.

Deferred:
- interactive Services control;
- LAN Network Mode.

The deferred code remains in the repository but is not exposed in the primary navigation.

## Native app

Run:

```bash
cd ~/Documents/CodeLab
./scripts/build-app.sh
```

Output:

```text
dist/CodeLab.app
```

The app bundle contains:
- executable;
- SwiftPM resource bundle;
- CodeLab `.icns`;
- Info.plist;
- bundle identifier/version/build metadata;
- ad-hoc signature for local RC testing.

## Preflight

```bash
./scripts/release-preflight.sh
```

Preflight validates package/build/tests, resources, hidden deferred modules, dangerous process commands and the native app bundle.

## DMG

After preflight passes:

```bash
./scripts/build-dmg.sh
```

Output:

```text
dist/CodeLab-0.9.18.dmg
```

This DMG is suitable for local release-candidate testing only.

## Public 1.0 requirements

A public distribution still requires:
- Apple Developer ID Application certificate;
- hardened runtime/signing review;
- Apple notarization;
- stapling;
- final install/uninstall documentation.
