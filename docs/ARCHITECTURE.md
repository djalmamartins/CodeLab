# CodeLab Architecture

## Goal

Keep UI, environment discovery, project orchestration and privileged operations independent.

```text
SwiftUI Features
      |
      v
Application/Core
      |
      +--> Integrations (XAMPP, Apache, MariaDB, mkcert, dnsmasq, Git...)
      |
      +--> Persistence
      |
      +--> Privileged Helper (narrow operations only)
```

## Principles

1. CodeLab is not permanently coupled to XAMPP.
2. Each external tool is wrapped behind a dedicated integration.
3. Root access never belongs to the main UI process.
4. Apache changes are validated before activation.
5. Protected configuration is backed up before mutation.
6. Project naming and paths are validated before any command executes.
7. Shell commands are arguments, never concatenated untrusted command strings.

## Future service protocol

Apache, MariaDB and alternative providers should conform to a common service abstraction supporting status/start/stop/restart.
