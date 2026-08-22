# CodeLab 1.0.0 — Release Checklist

## Release gate

- [ ] `./scripts/release-preflight.sh` passes
- [ ] all Swift tests pass
- [ ] Release build passes
- [ ] official wordmark is correct
- [ ] official app icon is correct
- [ ] CodeLab.app launches from `/Applications`
- [ ] app opens without Terminal

## Environment

- [ ] XAMPP is detected automatically
- [ ] missing-XAMPP state is understandable
- [ ] Apache runtime status is correct
- [ ] MariaDB runtime status is correct
- [ ] mkcert is detected
- [ ] dnsmasq is detected
- [ ] Git is detected

## Project workflow

- [ ] existing project discovery works
- [ ] Integrate preserves source code
- [ ] Finder project button works
- [ ] browser project button works
- [ ] database name is displayed
- [ ] `www.<project>.lab` works
- [ ] HTTPS is trusted
- [ ] a real folder such as `/examples/` is directly accessible
- [ ] subdomain creation validates before success
- [ ] Git integration works

## Safety / recovery

- [ ] Project Doctor reports useful failures
- [ ] Protected Repair creates a backup first
- [ ] Backup/Restore works
- [ ] source code is not overwritten by Repair
- [ ] MariaDB data is not silently deleted
- [ ] no broad Apache/MySQL kill commands are present

## Packaging

- [ ] `./scripts/build-app.sh` passes
- [ ] `./scripts/build-dmg.sh` passes
- [ ] DMG opens
- [ ] drag-to-Applications works
- [ ] application icon is correct in Finder/Dock
- [ ] About reports 1.0.0 / build 1000

## Public distribution only

- [ ] Apple Developer ID Application certificate selected
- [ ] `CODELAB_SIGN_IDENTITY` configured
- [ ] Hardened Runtime signature verifies
- [ ] DMG built from Developer-ID-signed app
- [ ] `CODELAB_NOTARY_PROFILE` configured
- [ ] `./scripts/notarize.sh` passes
- [ ] notarization ticket is stapled and validates

## Git release

- [ ] generated `dist/` artifacts are not tracked
- [ ] working tree is clean
- [ ] final commit created
- [ ] tag `v1.0.0-rc.1` created for RC
- [ ] after RC acceptance, final tag `v1.0.0` created
