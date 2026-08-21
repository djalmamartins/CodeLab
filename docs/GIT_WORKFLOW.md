# CodeLab Git Workflow

CodeLab itself is versioned with Git.

## Branches

- `main`: stable development line.
- Feature/fix branches may be used later when changes become larger.

## Versioning

Use semantic-style application versions:

- `0.4.0` — feature milestone
- `0.4.1` — patch/update
- `0.5.0` — next feature milestone
- `1.0.0` — first stable release

Tags use the `v` prefix:

```bash
git tag -a v0.4.1 -m "CodeLab 0.4.1"
```

## Normal workflow

```bash
git status
git add .
git commit -m "Describe the change"
```

Before a release:

```bash
swift build --target CodeLabCore
git status
git tag -a vX.Y.Z -m "CodeLab X.Y.Z"
```

## Never commit

- `.build/`
- Xcode `DerivedData`
- user-specific `xcuserdata`
- `.env`
- TLS private keys/certificates
- local CodeLab runtime data
- logs

## Remote repository

Local Git does not require GitHub. A GitHub/GitLab remote can be added later:

```bash
git remote add origin <repository-url>
git push -u origin main
git push --tags
```
