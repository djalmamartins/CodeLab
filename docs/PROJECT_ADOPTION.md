# Project Discovery and Adoption

CodeLab scans the configured XAMPP `htdocs` directory.

## States

- **Managed**: the project contains `.codelab.json`.
- **Detected**: CodeLab found the directory, but has not adopted it.

## Favicons

CodeLab checks the active document root and project root for:

1. `favicon.svg`
2. `favicon.png`
3. `favicon.ico`
4. `apple-touch-icon.png`

When none is found, the UI displays the project's initial.

## Integrate

Integrate is designed for projects created manually before CodeLab.

It does not replace application source files. It:

- preserves an existing `.env`;
- initializes Git only when `.git` is missing;
- creates `{project}_db` with `CREATE DATABASE IF NOT EXISTS`;
- creates an mkcert certificate only when CodeLab's certificate is missing;
- installs/updates the CodeLab Apache VirtualHost after Apache validation;
- writes `.codelab.json` last, so a project is marked Managed only after integration completes.

Apache changes use the same administrator-authorized flow as new project creation.
