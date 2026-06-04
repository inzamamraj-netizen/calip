# Contributing to Calip

First off, thank you for considering contributing to Calip! This document provides guidelines for setting up your local environment, building the app, and submitting your changes.

## Prerequisites

To build and run Calip locally, you will need:
- A Mac running **macOS 15 (Sequoia)** or later.
- **Xcode 26** or later.
- **XcodeGen** to manage the Xcode project:
  ```bash
  brew install xcodegen
  ```

## Local Development Workflow

### 1. Build and Run

Do not run `xcodebuild` directly or edit the `.xcodeproj` file manually. We use a generation-based project workflow.

Generate the project, build, and run the app with the wrapper script:
```bash
scripts/build_and_run.sh
```

- **First Run Setup**: On the first run, the script sets up a stable self-signed code-signing identity (named `Calip Self-Signed`) in your login keychain. This requires entering your macOS login password once.
  - **Why?** macOS privacy permissions (TCC) are tied to code-signing signatures. Using a stable local certificate prevents macOS from prompting you to re-grant Screen Recording, Accessibility, and Input Monitoring permissions on every clean build.
- **Options**:
  - `--release`: Build in Release configuration instead of Debug.
  - `--no-launch`: Compile the app but do not start it.
  - `--no-signing-setup`: Avoid touching your local keychain and use ad-hoc signing (note: you will have to re-grant permissions on every build).
  - `--no-generate`: Build the project using the existing `.xcodeproj` without regenerating it.

### 2. Project Layout & XcodeGen

`project.yml` is the **single source of truth** for project settings, targets, files, and dependencies.
- **Never edit the project file (`project.pbxproj`) directly**. Your edits will be overwritten the next time XcodeGen runs.
- When adding new swift files, resources, entitlements, plist keys, or configurations, edit `project.yml` or `Info.plist` and then run the build script (or `xcodegen generate` manually) to regenerate `Calip.xcodeproj`.

### 3. Architectural Rules & Invariants

- **Strict Concurrency**: The codebase is designed around Swift 6 strict concurrency rules (`SWIFT_STRICT_CONCURRENCY: complete`). Make sure your changes compile warning-free under these rules.
- **Main Actor Thread Safety**:
  - `OverlayState` is marked `@MainActor` and `@Observable`.
  - All `Tool` protocol operations execute on the `@MainActor`.
  - Background engines (`CaptureEngine`, `AccessibilityEngine`, `VisionEngine`, `SnapEngine`, etc.) are independent actors that route their updates back to the `@MainActor` via `Task { @MainActor in ... }`.
- **Coordinate Spaces**: Mouse events and tool calculations use screen-local coordinates (Y-up, origin at the bottom-left of the current screen), converted using the `CoordinateSpace` utility. Do not bypass `CoordinateSpace` for mouse events.

## Adding Features

### Adding a New Measurement Tool
1. Create a class conforming to the `Tool` protocol under `Calip/Tools/`.
2. Add a new case to `ToolKind` (`Calip/UI/ToolKind.swift`) to register its hotkeys and palette icon.
3. Register the new tool class in `ToolRegistry` (`Calip/Tools/ToolRegistry.swift`).

### Adding an Export Format
1. Add a case to `Exporter.Format` (`Calip/Export/Exporter.swift`).
2. Add a new exporter file in `Calip/Export/` conforming to the export protocol (see `PNGExporter.swift` for reference).

## Submitting Pull Requests

1. **Clean Attributes**: Ensure your files do not contain macOS extended attributes (`xattrs`) like `com.apple.provenance` by running:
   ```bash
   find Calip CalipTests scripts project.yml -exec xattr -c {} +
   ```
2. **Build and Lint**: Make sure the app compiles successfully by running `scripts/build_and_run.sh --no-launch --no-signing-setup`.
3. **Commit Messages**: Write clear, descriptive commit messages.
4. **Pull Request**: Open a PR using our PR template. Provide details on what changes you made and how you verified them.
