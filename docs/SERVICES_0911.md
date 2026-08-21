# CodeLab 0.9.11 — Services

## State model

A service's **Running/Stopped** state now refers specifically to the detected XAMPP installation.

CodeLab combines three signals:

1. XAMPP service controller (`ctl.sh status`);
2. processes whose command belongs to the XAMPP root;
3. listeners on the service's default ports whose owning process belongs to XAMPP.

A port occupied by another application is a **conflict**, not proof that XAMPP is running.

## Apache

Ports checked:

- 80
- 443

## MariaDB

Port checked:

- 3306

## Stop

CodeLab first runs the service's own XAMPP controller:

- Apache: `apache2/scripts/ctl.sh stop`
- MariaDB: `mysql/scripts/ctl.sh stop`

If needed, it uses the XAMPP wrapper as a second service-scoped attempt. It then waits until XAMPP's controller, processes and owned listeners all report stopped.

CodeLab does not kill competing processes. If a Homebrew/system Apache or MySQL instance remains on a port, the Services screen identifies it separately.

## Why a site can still open after XAMPP Apache stops

If another process owns port 80/443, a browser may continue receiving a page even though XAMPP Apache is correctly stopped. The Port Conflicts panel exposes this situation instead of hiding it behind a misleading Running/Stopped status.
