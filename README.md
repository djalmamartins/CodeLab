# CodeLab 0.9.0

**Local Development Environment for macOS** built with Swift and SwiftUI.

CodeLab is a native macOS interface for managing local development environments. The first integration target is XAMPP, while the architecture keeps service integrations isolated so Homebrew PHP, Nginx, Docker and other stacks can be added later.

## Current visual milestone

Version 0.3.0 implements the approved CodeLab visual direction as real SwiftUI components rather than a static mockup.

The dashboard now includes:

- CodeLab logo/wordmark generated with native SwiftUI shapes;
- branded sidebar and top toolbar;
- welcome banner;
- Apache, MariaDB, PHP, HTTPS and DNS cards;
- automatic project discovery from XAMPP `htdocs`;
- `.lab` URL and `_db` database conventions;
- System Health panel backed by the environment scanner;
- Quick Actions;
- project templates;
- redesigned Projects and Settings screens.

## Default conventions

For a project called `organic`:

- URL: `https://organic.lab`
- Database: `organic_db`
- XAMPP path: `/Applications/XAMPP/xamppfiles/htdocs/organic`
- Preferred Document Root: `public`
- HTTPS: enabled by default
- Git: enabled by default

## Project structure

```text
CodeLab/
├── Package.swift
├── Sources/
│   ├── CodeLab/
│   │   ├── App/
│   │   ├── DesignSystem/
│   │   └── Features/
│   └── CodeLabCore/
│       ├── Integrations/
│       ├── Models/
│       ├── Services/
│       └── Utilities/
├── Tests/
└── docs/
    ├── ARCHITECTURE.md
    ├── DEVELOPMENT.md
    ├── PRIVILEGED_HELPER.md
    ├── ROADMAP.md
    ├── SECURITY.md
    ├── brand-reference.png
    └── design-reference.png
```

## Open in Xcode

On macOS, open `Package.swift` with Xcode and run the `CodeLab` executable target.

The UI target requires macOS because SwiftUI/AppKit are Apple frameworks. `CodeLabCore` has no SwiftUI dependency and can be validated separately.

## Validation

For this package revision:

- all SwiftUI source files pass Swift parser validation;
- `CodeLabCore` builds successfully with Swift 6 in the validation environment;
- full SwiftUI compilation must be performed in Xcode on macOS.

## Next milestone — 0.3 Project Engine

The next milestone will turn the project preview into actual environment provisioning:

- create and import projects;
- `*.lab` wildcard DNS;
- mkcert certificates;
- Apache VirtualHosts;
- MariaDB `{project}_db` creation;
- `.env` generation;
- Git initialization;
- safe privileged helper;
- configuration backups and rollback.


## Project Discovery & Adoption — 0.3.1

- Recent Projects now looks for a project favicon (`favicon.svg`, `favicon.png`, `favicon.ico` or `apple-touch-icon.png`) in the document root and project root.
- Projects created by CodeLab receive `.codelab.json` metadata and are shown as **Managed**.
- Existing folders without metadata are shown as **Detected**.
- **Integrate** adopts an existing project without replacing its source code. It creates only missing local integration pieces: `.env`, Git repository, `{project}_db`, mkcert certificate, Apache VirtualHost and `.codelab.json`.
- **Refresh** rescans `htdocs` and updates favicons/status.
- Existing `.env` files are preserved during integration.


## Permission & DocumentRoot Repair — 0.3.2

CodeLab now normalizes safe web permissions when creating, integrating or repairing a project:

- owner: read/write and directory traversal;
- Apache/other local users: read and directory traversal;
- **CodeLab does not use `chmod 777`.**

Equivalent permission policy:

```bash
chmod -R u+rwX,go+rX <project>
```

CodeLab also detects the real web entry point by looking for `index.php`, `index.html` or `index.htm` in `public/`, `web/`, `www/`, `htdocs/` and the project root. This repairs projects that previously received an incorrect `/public` DocumentRoot.

Managed projects now display **Repair**, which safely reapplies permissions, database/SSL checks and Apache VirtualHost configuration.


## XAMPP Defaults & .htaccess — 0.3.3

CodeLab now hides standard XAMPP infrastructure folders from project discovery, including:

- `dashboard`
- `img`
- `webalizer`
- `xampp`
- `licenses`
- `applications`
- `phpmyadmin`
- `cgi-bin`
- `icons`
- `manual`

New projects receive a `.htaccess` in the active DocumentRoot. Existing projects receive one only when no `.htaccess` already exists, so CodeLab never overwrites a project's current rewrite/security rules.

The generated `.htaccess` disables directory listing and enables a safe `index.php` front-controller fallback only when an `index.php` exists.


## Runtime, Starter Index & Git — 0.4.0

- Integrate/Repair creates a minimal `index.php` only when the active DocumentRoot has no `index.php`, `index.html` or `index.htm`.
- Added **Restart XAMPP** quick action. macOS requests administrator authorization; CodeLab does not retain root privileges.
- Added per-project **Git** action: initializes the repository when needed, stages files and creates `Initial CodeLab setup` when Git user identity is already configured.
- CodeLab does not silently change global `user.name` or `user.email`.
- Remote GitHub/GitLab publishing is intentionally separate from local Git initialization because it requires repository destination and authentication.


## Git repository — 0.4.1

The CodeLab source is now prepared to be maintained as a Git repository.

- default branch: `main`;
- SwiftPM/Xcode/macOS build artifacts are ignored;
- `.env`, certificates and private keys are ignored;
- release tags follow `vX.Y.Z`;
- Git workflow is documented in `docs/GIT_WORKFLOW.md`.

CodeLab-managed projects may also use Git independently; the CodeLab repository and each managed project's repository remain separate.


## Runtime & Diagnostics — 0.5.0

CodeLab now follows an **Apply → Validate → Verify → Report** runtime policy.

### Services

- Apache and MariaDB are controlled independently.
- Start / Stop / Restart actions are available from the Services screen.
- Runtime checks inspect process IDs and listening ports.
- The legacy Web Stack restart no longer touches ProFTPD.

### Project Doctor

Each project can run end-to-end diagnostics for:

- project directory;
- real DocumentRoot entry point;
- `.htaccess`;
- readable permissions;
- Git repository;
- `.codelab.json`;
- local certificate + private key;
- Apache VirtualHost;
- `{project}_db`;
- `.lab` DNS resolution;
- trusted HTTPS response using the actual local endpoint.

A failed Doctor report can invoke **Repair Everything**, which reuses CodeLab's safe integration/repair pipeline.

### Certificates

The Certificates screen shows:

- mkcert availability;
- local CA root;
- CodeLab certificate/key presence per project.

Certificate files alone do not mean HTTPS is healthy; Project Doctor performs the end-to-end verification.

### Logs

The Logs screen reads the latest Apache and MariaDB error logs directly from XAMPP, making service failures diagnosable without leaving CodeLab.


## XAMPP service isolation fix — 0.5.1

CodeLab now uses only service-specific XAMPP commands for Apache and MariaDB. ProFTPD is not touched by normal CodeLab runtime actions.


## Developer Tools — 0.6.0

### Databases
The Databases module is now functional:
- lists MariaDB databases;
- identifies protected system databases;
- creates databases;
- deletes non-system databases;
- imports `.sql`;
- exports `.sql`;
- opens XAMPP phpMyAdmin.

### Certificates
Project certificates can be regenerated from the SSL screen. CodeLab recreates the mkcert certificate, updates the Apache VirtualHost, validates Apache configuration and restarts Apache.

### Templates
New Project now supports:
- Empty Project
- Basic PHP
- Organic UI starter
- MovesOS starter
- PHP API starter

Templates define starter project structure; they do not download external frameworks.

### Terminal and VS Code
The corresponding sidebar modules now list detected projects and open the selected project directly in Terminal or Visual Studio Code.


## Git & Official Brand Assets — 0.7.0

### Official SVG brand
The temporary SwiftUI-drawn CodeLab mark was removed. The application now packages and renders the official SVG assets:

- `codelab-mark.svg`
- `codelab-logo.svg`
- `codelab-logo-mono.svg`

Swift Package Manager processes `Sources/CodeLab/Resources`, and the Design System loads the SVG files from `Bundle.module`.

### Git module
CodeLab now includes a dedicated Git screen for each detected project:

- repository detection;
- current branch;
- working-tree changes;
- last commit;
- ahead/behind counters when an upstream exists;
- configure/update `origin`;
- commit all current changes;
- fetch;
- pull with fast-forward only;
- push and first upstream setup.

Authentication remains delegated to the user's normal Git/SSH configuration. CodeLab does not store GitHub/GitLab passwords or tokens.


## Canonical WWW & Subdomains — 0.8.0

CodeLab now enforces a canonical local-domain convention:

- project base domain: `organic.lab`;
- canonical application URL: `https://www.organic.lab`;
- `http://organic.lab` and `https://organic.lab` redirect to the canonical `www` host;
- `http://www.organic.lab` upgrades to HTTPS;
- registered subdomains such as `api.organic.lab`, `admin.organic.lab` and `docs.organic.lab` preserve their hostname and use HTTPS.

The existing dnsmasq `.lab` wildcard resolves subdomains to `127.0.0.1`. CodeLab stores the project's registered subdomain labels in `.codelab.json` and generates the corresponding Apache `ServerAlias` entries.

Certificates include:

- `organic.lab`
- `www.organic.lab`
- `*.organic.lab`

so first-level project subdomains are covered by the same CodeLab-managed mkcert certificate.


## Browser Toolbar & Diagnostics — 0.9.0

### Updated official brand
The three supplied CodeLab SVG assets were replaced in the packaged brand resource directory. The sidebar uses the official horizontal logo and mark; the top toolbar no longer repeats the CodeLab logo.

### Browser-style quick toolbar
The previous Dashboard **Quick Actions** card was removed. Its workflows now live in a browser-like horizontal toolbar at the top of the application.

Available tabs/actions include:

- New Project
- Projects
- Domains
- Databases
- SSL
- Git
- Doctor
- Terminal
- VS Code
- Logs
- Services
- phpMyAdmin

The current module is visually represented as the active tab. The toolbar scrolls horizontally when the window is narrower.

### Diagnostics
Project Doctor now also has a dedicated Diagnostics module:
- Run Doctor per project;
- Run All projects;
- view all checks in one place;
- Repair projects with detected issues.

This complements the smaller Project Doctor controls already available from Projects.


## LAN Network Mode — 0.9.5

CodeLab can expose individual projects to other devices on the same local network.

Example:

- Mac local development URL: `https://www.organic.lab`
- LAN testing URL: `http://192.168.2.165:8081`

Each enabled project receives its own available port. CodeLab writes a dedicated Apache `Listen` + `VirtualHost` entry, restarts Apache, verifies that the port is listening and performs a local HTTP probe before reporting the project as ready.

The Network screen includes a QR Code, making it easy to open the project from iPhone, iPad, Android or another computer.

LAN access is deliberately HTTP by default. The existing mkcert CA is trusted only on the development Mac unless installed separately on another device; using HTTP avoids certificate warnings during cross-device responsive testing.

Network Mode is opt-in and disabled for every project by default. It is intended only for trusted private LANs. Do not expose CodeLab LAN ports through router port forwarding.
