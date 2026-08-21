# CodeLab Backup & Restore

CodeLab 0.9.6 introduces configuration snapshots to make system-changing operations recoverable.

## Storage

Snapshots are stored in:

`~/Library/Application Support/CodeLab/Backups/`

Each snapshot has its own directory and `snapshot.json` manifest.

## Protected configuration

Depending on availability and project context, a snapshot can contain:

- XAMPP `etc/httpd.conf`
- XAMPP `etc/extra/httpd-vhosts.conf`
- CodeLab `etc/extra/codelab-vhosts.conf`
- project `.codelab.json`
- project web-root `.htaccess`
- CodeLab-managed project certificates
- readable Homebrew `dnsmasq.conf`

## Automatic snapshots

CodeLab creates a snapshot before:

- integrating an existing project;
- enabling or disabling project LAN access;
- changing project domains/subdomains;
- regenerating HTTPS certificates.

## Restore safety

Restore itself first creates a new snapshot of the current state. This means a restore can be reversed by restoring the newer safety snapshot.

CodeLab Restore does not replace application source code or MariaDB data. Those require a separate project/database backup strategy and are deliberately outside configuration restore.

## Privileges

Snapshot creation does not elevate privileges. CodeLab backs up only configuration files it can read. System-owned files that require elevated privileges are not silently copied or changed.
