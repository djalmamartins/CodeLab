# CodeLab 0.6 Developer Tools

## Databases
CodeLab uses the MySQL/MariaDB client shipped with XAMPP. System databases cannot be deleted from the UI. Import/export use SQL files selected with native macOS file panels.

## Templates
Templates are local starter structures, not remote package installers. Organic UI and MovesOS starters prepare their expected directories so actual framework/system content can be added later.

## SSL
Regenerate deletes only the CodeLab-managed certificate directory for that project, asks mkcert for a fresh certificate, rewrites the CodeLab Apache VirtualHost, validates Apache syntax and restarts Apache.

## Terminal
Terminal opens with `cd` already set to the selected project directory.

## VS Code
CodeLab uses macOS `open -a "Visual Studio Code" <project>` so it does not depend on the optional `code` shell command.
