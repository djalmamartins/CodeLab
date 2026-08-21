# CodeLab 0.9.16 — Routing & Runtime

## XAMPP runtime detection

CodeLab no longer depends on `ctl.sh status`.

Apache is considered active when CodeLab can confirm one or more of:
- XAMPP's `logs/httpd.pid` points to a live PID;
- `http://127.0.0.1/` responds;
- a default Apache port is visibly owned by the XAMPP process.

MariaDB is considered active when CodeLab can confirm one or more of:
- a live PID from XAMPP's MySQL/MariaDB pid files;
- XAMPP `mysqladmin ping` succeeds;
- port ownership can be tied to the XAMPP process.

## Project-root folders with public/ DocumentRoot

For projects where the real web DocumentRoot is `public/`, CodeLab keeps `public/` as the secure root but can publish non-private top-level development directories using Apache Alias directives.

Example:

```text
organic/
├── public/
│   └── index.php
├── exemples/
├── docs/
├── vendor/        # never exposed
├── storage/       # never exposed
└── .env           # never exposed
```

`https://www.organic.lab/exemples/` can therefore work without changing the application's main DocumentRoot.

Run **Repair Everything** once after upgrading an existing managed project so CodeLab rewrites its VirtualHost with the new aliases.

## Release preflight

On the development Mac:

```bash
cd ~/Documents/CodeLab
./scripts/release-preflight.sh
```

The preflight performs the release build, tests, resource checks, unsafe-process-command checks and native app bundle generation.
