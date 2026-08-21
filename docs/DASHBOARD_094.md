# CodeLab Dashboard 0.9.4

The 0.9.4 Dashboard consolidates the main local-development status into one screen.

## Header and sidebar
The CodeLab logo occupies a 52pt sidebar header aligned with the main application toolbar. Operational navigation remains in the upper sidebar group. Diagnostics and Templates are intentionally separated into a secondary group lower in the sidebar.

## Summary cards
Dashboard cards provide direct navigation and live counts for:
- Projects
- MariaDB project databases
- configured project hosts/subdomains
- running CodeLab runtime services
- local certificate/key pairs

## Recent Projects
Recent projects show favicon/initial, project path, canonical `www.<project>.lab` hostname and HTTPS state. The external-link control opens the canonical project URL.

## Environment Status
The environment panel combines runtime state and tool detection for Apache, MariaDB, PHP, dnsmasq, mkcert and Git.

## Quick Tools
The bottom utility strip provides shortcuts for Terminal, VS Code, phpMyAdmin, Logs and New Project. Templates are not shown in Dashboard; they remain available from the secondary sidebar section.
