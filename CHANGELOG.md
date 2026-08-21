# CodeLab Changelog

## 0.9.0
- Replaced packaged CodeLab SVGs with the newly supplied official assets.
- Removed the repeated logo from the top toolbar.
- Rebuilt Quick Actions as browser-style tabs in the top toolbar.
- Removed the old Quick Actions card from Dashboard.
- Added direct top-level access to Projects, Domains, Databases, SSL, Git, Doctor, Terminal, VS Code, Logs, Services and phpMyAdmin.
- Added dedicated Diagnostics module with Run All and per-project Repair actions.
- Updated visible version to 0.9.0.

## 0.8.0
- Made `www.<project>.lab` the canonical project URL.
- Bare `.lab` domains now redirect to canonical www over HTTPS.
- Added Domains module for registering per-project subdomains.
- Added subdomain persistence in `.codelab.json` with backward-compatible metadata decoding.
- Apache VirtualHosts now handle canonical www, bare-domain redirects and registered subdomains.
- mkcert generation explicitly covers bare, www and wildcard project domains.
- Dashboard and Projects now open/show canonical www URLs.
- Project Doctor now verifies the canonical www endpoint.
- Added domain convention tests.
- Updated visible version to 0.8.0.

## 0.7.0
- Replaced the provisional SwiftUI-drawn logo with the official CodeLab SVG brand assets.
- Added SwiftPM resource packaging for CodeLab brand assets.
- Added dedicated Git module with repository status, branch, changes, last commit and ahead/behind state.
- Added Git commit, remote origin, fetch, pull and push actions.
- Git credentials remain managed by the user's existing Git/SSH configuration.
- Removed the unreachable default branch from the main sidebar switch.
- Updated visible version to 0.7.0.

## 0.6.0
- Added functional MariaDB database manager.
- Added create/delete/import/export SQL and phpMyAdmin access.
- Added SSL certificate regeneration action.
- Added functional Empty, PHP, Organic UI, MovesOS and PHP API starter templates.
- Added Terminal project launcher.
- Added Visual Studio Code project launcher.
- Replaced remaining 0.6 milestone placeholders with functional screens.
- Updated visible version to 0.6.0.

## 0.5.1
- Removed general XAMPP stop/start behavior from normal runtime handling.
- Apache and MariaDB now restart independently.
- ProFTPD is no longer touched by CodeLab web-stack actions.
- Added regression coverage for full-XAMPP lifecycle commands.
- Updated visible version to 0.5.1.

## 0.5.0
- Added independent Apache and MariaDB runtime controls.
- Added PID/listening-port verification after service actions.
- Added Project Doctor with folder, entry point, .htaccess, permissions, Git, metadata, database, DNS, VirtualHost, certificate and HTTPS checks.
- Added Repair Everything workflow.
- Added Certificates SSL screen with mkcert/local-CA/project certificate inspection.
- Added Apache/MariaDB Logs screen.
- Web stack restart no longer touches ProFTPD.
- Updated visible version to 0.5.0.

## 0.4.1
- Prepared CodeLab itself for Git version control.
- Added hardened Swift/Xcode/macOS `.gitignore`.
- Added `.env.example`.
- Added documented Git workflow and release tags.
- Explicitly excludes certificates, private keys and local runtime files.
- Updated visible version to 0.4.1.

## 0.4.0
- Added starter index creation for integrated projects with no entry point.
- Added Restart XAMPP quick action.
- Added local Git initialize/stage/initial-commit action per project.
- Preserved existing index files and Git configuration.
- Updated visible version to 0.4.0.

# CodeLab Changelog

## 0.3.3
- Hid default XAMPP infrastructure directories from project discovery.
- New projects now receive a `.htaccess` in their active DocumentRoot.
- Integrating/repairing existing projects creates `.htaccess` only when missing.
- Generated `.htaccess` disables directory listing and provides a safe `index.php` rewrite fallback.
- Updated visible version to 0.3.3.

# CodeLab Changelog

## 0.3.2
- Fixed Apache 403 caused by unreadable/untraversable project files and directories.
- Added safe permission normalization (`u+rwX,go+rX`) instead of insecure `777`.
- Added smart DocumentRoot detection based on the actual index file.
- Added Repair action for already-managed projects.
- Repair rewrites the Apache VirtualHost using the detected DocumentRoot.
- Updated visible version to 0.3.2.

## 0.3.1
- Added favicon discovery for project rows.
- Added Managed/Detected project states using `.codelab.json`.
- Added Refresh controls for project discovery.
- Added safe Integrate flow for existing projects.
- Integration preserves existing source code and `.env`, while configuring missing Git, database, SSL and Apache integration.
- Updated visible app version to 0.3.1.

# Changelog

## 0.3.0
- Project Engine enabled.
- Create Project now creates the project folder and public structure.
- Generates .env and .gitignore.
- Initializes Git when enabled.
- Creates `{project}_db` in XAMPP MariaDB when possible.
- Generates mkcert certificates for the project and wildcard subdomains.
- Installs an Apache HTTP/HTTPS VirtualHost and validates it with `apachectl -t`.
- Requests macOS administrator authorization only for Apache configuration/restart.
- Shows progress and creation errors in the Projects screen.

## 0.3.0

- Corrige inicialização do app quando executado via Swift Package/Xcode.
- CodeLab agora usa política de aplicação macOS regular.
- Ativa e traz a janela principal para frente automaticamente.
- Faz o app aparecer no Dock durante a execução.
- Centraliza a janela na primeira abertura.

## 0.3.0

- Corrige o banner do Dashboard para usar `background` com uma view composta (`ZStack`) de forma compatível com SwiftUI no macOS.
- Remove o uso inválido de `background(_:in:fillStyle:)` com `ZStack`.
- Mantém os gradientes sobrepostos e o recorte arredondado do visual original.
- Atualiza a identificação visual da versão para 0.3.0.

## 0.3.0 — 2026-08-21

- Corrige referências de cores customizadas em `foregroundStyle` usando `Color.codeLabBlue`, `Color.codeLabGreen` e `Color.codeLabPurple`.
- Mantém as correções de visibilidade pública de `EnvironmentScanner` e `XAMPPDetector`.
- Pacote preparado para reabrir no Xcode e recompilar sem edição manual dessas correções.

## 0.2.1
- Corrige acesso público a `EnvironmentScanner` e `XAMPPDetector` entre os módulos `CodeLabCore` e `CodeLab`.
- Adiciona `public init()` ao `EnvironmentScanner`.


## 0.2.0 — Visual Foundation

- New CodeLab visual identity in SwiftUI.
- Added reusable `CodeLabMark` and `CodeLabWordmark` components.
- New dark macOS dashboard inspired by the approved visual reference.
- Custom sidebar and top toolbar.
- Welcome banner and branded gradients.
- Service cards for Apache, MariaDB, PHP, HTTPS and DNS.
- Project discovery now scans the configured XAMPP `htdocs` directory.
- Detected folders automatically map to `project.lab` and `project_db` previews.
- System Health panel based on real environment detection.
- Quick Actions and Templates sections.
- Projects and Settings redesigned using the same design system.
- Added design and brand reference files to `docs/`.
- `CodeLabCore` remains independent from SwiftUI.

## 0.1.0 — Foundation

- Initial Swift/SwiftUI foundation.
- Environment scanning for XAMPP, PHP, Apache, MariaDB, mkcert, dnsmasq, Git, Composer and Node.
- Project naming rules for `.lab` and `_db`.
