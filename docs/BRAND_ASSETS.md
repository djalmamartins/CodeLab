# CodeLab Brand Assets

CodeLab uses the official SVG files packaged under:

`Sources/CodeLab/Resources/Brand/`

## Files

- `codelab-mark.svg`: primary application/UI mark.
- `codelab-logo.svg`: horizontal CodeLab signature.
- `codelab-logo-mono.svg`: monochrome mark.

`CodeLabLogo.swift` no longer redraws the logo with SwiftUI paths. It loads the packaged SVG resource through `Bundle.module` and AppKit `NSImage`, ensuring the same approved artwork is used throughout the application.

The app icon (`AppIcon`) will be completed when CodeLab moves from a Swift Package executable to the final macOS `.app` packaging milestone.
