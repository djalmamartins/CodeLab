# CodeLab 0.9.9 — App Packaging Candidate

0.9.9 is the final packaging milestone before the 1.0 release candidate.

## Brand fix

The full CodeLab SVG is rendered with its original aspect ratio. The sidebar constrains its width rather than forcing it into a width/height rectangle. This prevents the wordmark and subtitle from appearing compressed or distorted.

## Native .app build

On macOS:

```bash
cd ~/Documents/CodeLab
./scripts/build-app.sh
```

Output:

`dist/CodeLab.app`

To test it:

```bash
open dist/CodeLab.app
```

The script performs a SwiftPM Release build and creates a standard macOS application bundle with `Contents/MacOS`, `Contents/Resources` and `Info.plist`.

## Not yet 1.0 distribution

0.9.9 intentionally does not pretend to be a signed/notarized public release. Apple Developer signing, notarization and DMG distribution are the next release step.
