# CodeLab 1.0.0 Release Candidate

This RC represents the frozen 1.0 product scope.

## Included

Project discovery/integration, `.lab` domains, HTTPS/mkcert, MariaDB association, Git, Project Doctor, Protected Repair, Backup/Restore, runtime monitoring, native macOS app packaging and DMG creation.

## Deferred beyond 1.0

Interactive Services control and LAN Network Mode remain internal/deferred.

## Local RC build

```bash
./scripts/release-preflight.sh
./scripts/build-dmg.sh
```

Local RC builds use ad-hoc signing when `CODELAB_SIGN_IDENTITY` is not set.

## Public signed build

```bash
export CODELAB_SIGN_IDENTITY="Developer ID Application: ..."
./scripts/release-preflight.sh
./scripts/build-dmg.sh
```

Then configure a notarytool keychain profile and run:

```bash
export CODELAB_NOTARY_PROFILE="codelab-notary"
./scripts/notarize.sh
```

Public release is not considered complete until Developer ID signing and Apple notarization succeed.
