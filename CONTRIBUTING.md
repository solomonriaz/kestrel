# Contributing to Kestrel

Thanks for helping make Kestrel sharper, faster, and more reliable.

## Local Development (macOS 14+, Xcode 16+)

1. Run the core test suite via SwiftPM:
   ```bash
   swift test --parallel
   ```
2. Generate the Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen):
   ```bash
   brew install xcodegen
   xcodegen generate
   open Kestrel.xcodeproj
   ```
3. Build a Release bundle and DMG:
   ```bash
   make dmg
   ```

## Guidelines

- Keep parsing, heuristics, conflict analysis, anomaly detection, and safety policies inside `Sources/KestrelCore` with zero SwiftUI/AppKit dependencies so they remain headless-testable via `swift test`.
- Add XCTest coverage in `Tests/KestrelCoreTests` for every parser quirk, detection rule, or safety boundary you introduce.
- Preserve Kestrel's local-first guarantee: never add telemetry, outbound network calls, or destructive auto-kill behaviors.
- Never commit generated `.xcodeproj` bundles or `build/` outputs.
