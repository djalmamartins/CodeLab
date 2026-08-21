# CodeLab 0.9.12 — Verified XAMPP Start/Stop

The Apache log confirms the real XAMPP server process command:

`/Applications/XAMPP/xamppfiles/bin/httpd ...`

CodeLab 0.9.12 uses that ownership signal directly.

## Start

1. Verify required ports are not occupied by non-XAMPP processes.
2. Run the official XAMPP `startapache` / `startmysql` action.
3. Wait for the real XAMPP process path to appear.
4. Use the service-specific `ctl.sh start` once as a fallback if required.
5. Report Running only after the real process is present.

## Stop

1. Run the official XAMPP `stopapache` / `stopmysql` action.
2. Wait for the real XAMPP process to disappear.
3. Use the service-specific `ctl.sh stop` once as a fallback.
4. If the XAMPP-owned process is still alive, verify its PID and command path again.
5. Send graceful `SIGTERM` only to that verified XAMPP PID.
6. Report Stopped only after the XAMPP process is gone.

This matches the normal Apache log shutdown entry:

`AH00169: caught SIGTERM, shutting down`

That message is expected for a graceful Apache stop.
