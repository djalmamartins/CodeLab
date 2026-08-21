# Security Model

CodeLab must not grant the main SwiftUI process blanket administrator privileges.

## Privileged operations

A dedicated helper will be responsible only for explicitly supported operations. Inputs must be validated and mapped to typed operations; arbitrary command execution is prohibited.

## Apache configuration

Before replacing a protected configuration:

1. generate a candidate file in an unprivileged location;
2. validate project/domain/path values;
3. back up the active configuration;
4. install the candidate through the helper;
5. run Apache configuration validation;
6. restart only after successful validation;
7. automatically restore the backup if activation fails.

## Secrets

Database passwords and other generated credentials belong in the macOS Keychain, not UserDefaults or plaintext project metadata.

## Certificates

mkcert should run in the user context. Its local CA must never be copied or exported by CodeLab.
