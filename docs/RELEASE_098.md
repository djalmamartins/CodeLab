# CodeLab 0.9.8 — Stabilization

This milestone is a stabilization pass before packaging CodeLab as a macOS application.

## Changes

- Sidebar separators were removed to keep the navigation visually continuous.
- AppState no longer uses `await` for the synchronous BackupManager methods.
- Regression coverage includes:
  - project naming and canonical `www.<project>.lab`;
  - subdomain normalization;
  - Network Mode metadata and defaults;
  - Backup snapshot encoding;
  - Repair result accounting;
  - document-root discovery;
  - metadata version 3 compatibility;
  - protection against general XAMPP start/stop/restart commands.

## Release gate

The package must pass `swift test`, `swift build --target CodeLabCore`, and Swift frontend parsing for the application sources before the archive is produced.
