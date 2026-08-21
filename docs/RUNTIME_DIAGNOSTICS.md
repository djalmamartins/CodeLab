# Runtime & Diagnostics

## Principle

CodeLab must not assume that a command succeeded.

Every runtime action should follow:

1. Apply
2. Validate
3. Verify
4. Report

## Service isolation

Apache and MariaDB are independent CodeLab runtime services. A VirtualHost/SSL change restarts Apache only. Database work does not stop Apache. ProFTPD is outside the normal CodeLab project workflow.

## Project Doctor

Project Doctor checks the complete local route from project files to HTTPS:

`files → DocumentRoot → permissions → Apache → DNS → TLS → HTTP response`

The Doctor is diagnostic. Repair Everything delegates to the safe project integration pipeline and does not overwrite existing application source or `.env`.
