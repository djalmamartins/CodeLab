# CodeLab 0.9.10 — Runtime Reliability

## Apache Stop

CodeLab runtime status is now scoped to the detected XAMPP installation. A separate Homebrew/system `httpd` process or another process listening on ports 80/443 no longer makes XAMPP Apache appear to be running.

Stop Apache performs:

1. XAMPP `stopapache`.
2. A short wait for the XAMPP-owned `httpd` process to exit.
3. If required, XAMPP `apache2/scripts/ctl.sh stop`.
4. A final verification of XAMPP-owned process IDs.

CodeLab does not use `killall httpd`, `pkill`, or terminate unrelated Apache processes.

## Dashboard

Quick Tools now lives immediately below Environment Status in the right Dashboard column and uses a compact two-column layout.
