# Development

## Build

```bash
cd CodeLab
swift build
```

## Tests

```bash
swift test
```

## Run

```bash
swift run CodeLab
```

You can also open `Package.swift` directly in Xcode.

## Coding direction

- Swift concurrency for slow I/O/process checks.
- `@MainActor` for application state.
- no third-party dependency in Foundation.
- keep XAMPP-specific paths inside `Integrations/XAMPP`.
- use Keychain for secrets when database creation is introduced.
