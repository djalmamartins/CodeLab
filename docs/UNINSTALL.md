# CodeLab — Uninstall / Reset

Deleting `/Applications/CodeLab.app` does not delete projects or databases.

Optional application data:
`~/Library/Application Support/CodeLab/`

CodeLab-managed Apache configuration may remain under XAMPP `etc/extra/codelab/`.
Review backups before removing managed configuration.

CodeLab intentionally leaves project folders, Git repositories and MariaDB databases intact.
