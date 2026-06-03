# AGENTS.md — Calip

Repo: native macOS system-wide measurement overlay. Swift 6 strict concurrency, SwiftUI + AppKit, XcodeGen-driven Xcode project. See `README.md` for project description and `docs/ARCHITECTURE.md` for the deep dive — this file is the non-obvious, repo-specific gotchas an agent will miss.

## Build & run

- Use `scripts/build_and_run.sh`. Don't run `xcodebuild` directly.
- Flags: `--release`, `--no-launch`, `--no-generate`. The script also strips the `com.apple.provenance` xattr that Xcode 26+ adds to compiled outputs and which breaks ad-hoc codesign. Skipping that step is the #1 reason a fresh build fails to launch with "is damaged" Gatekeeper errors.
- One-shot xcodebuild fallback (for CI, no launch): see README §Verification. The post-build script in `project.yml` re-codesigns the bundle to keep the same fix in place for direct `xcodebuild` runs.
- Requires macOS 14+, Xcode 26+, `xcodegen` (`brew install xcodegen`). No SwiftPM, no `Package.swift`, no `Makefile`.

## Xcode project is generated

- `project.yml` (XcodeGen) is the only source of truth for the Xcode project.
- `Calip.xcodeproj/` is regenerated. **Never hand-edit `project.pbxproj`** — your changes get blown away on the next `xcodegen generate`. The build script does this automatically when `project.yml` is newer than the pbxproj.
- Tests, new sources, new Info.plist keys, new entitlements all go through `project.yml` and a regen.

## Tests

- There is **no test target in `project.pbxproj`** (zero references). The test target is intentionally disabled. `xcodebuild test` will fail.
- Test files are scaffolded in `CalipTests/` (`GeometryTests`, `HistoryStoreTests`, `HotkeyEngineBindingTests`, `UnitSystemTests`) but not wired up. Re-enable per the pattern in `docs/USER_GUIDE.md`; the known blocker is an xcodegen duplicate-swiftmodule issue with host-based unit tests.
- No `swift test`, no XCTest plan, no snapshot test framework. Don't add one without the user.

## Distribution signing

- Default: ad-hoc sign (`CODE_SIGN_IDENTITY: "-"`), no `DEVELOPMENT_TEAM`, Hardened Runtime ON. Good for local dev.
- For notarized distribution: `scripts/sign_and_notarize.sh <app> [keychain-profile]`. Default keychain profile is `precision-measure-pro-notarize`. Requires a Developer ID Application cert and a notarytool keychain profile set up on the machine.

## Architectural invariants

- `PMPApp` (SwiftUI `@main`, `Calip/App/PMPApp.swift`) is paired with `AppDelegate` via `NSApplicationDelegateAdaptor`. `AppDelegate` is the long-lived owner of overlay panels, status bar item, mouse monitor, screen-change observer. The Settings + command palette windows are SwiftUI scenes; everything else (per-screen overlay) is AppKit because SwiftUI `Window`/`WindowGroup` cannot express `NSPanel` at `.screenSaver` level with `.fullScreenAuxiliary`.
- One `OverlayPanel` (NSPanel subclass) per `NSScreen`, reconciled on `didChangeScreenParametersNotification` by `OverlayCoordinator`.
- Main overlay is permanently click-through. The control pill is the only interactive element of the overlay.
- `OverlayState` is `@MainActor @Observable`. `Tool` protocol is `@MainActor` (see `Tools/Tool.swift`). Engines (`CaptureEngine`, `AccessibilityEngine`, `VisionEngine`, `SnapEngine`, `HotkeyEngine`) are actors; they post results back via `Task { @MainActor in … }`. Don't mutate `OverlayState` from a non-main context.
- Mouse coordinates handed to `Tool` methods are **screen-local points, Y-up, origin at the bottom-left of the panel's NSScreen** — *not* `NSEvent.mouseLocation` (which is global, primary-monitor-relative) and *not* SwiftUI local. The doc comment on `Tool.mouseDown(at:modifiers:)` says this; the conversion lives in `CoordinateSpace`. Don't add new code paths that skip `CoordinateSpace`.
- All measurements are stored in **points**; conversions to px / in / mm / cm / pc go through `UnitSystem` (`UI/UnitSystem.swift`). 72 pt = 1 in is the baseline.

## Adding things

- New measurement tool: add a `Tool` conformer in `Tools/`, add a case to `ToolKind` (which drives registry + hotkey + palette), and ensure the registry in `Tools/ToolRegistry.swift` knows about it. Tool protocol's `livePoints` / `snapGuides` are what the SwiftUI `Canvas` renders — keep them cheap (called per frame).
- New export format: add a case to `Exporter.Format` (`Export/Exporter.swift`) and a new file in `Export/` conforming to the protocol. `PNGExporter` is the reference implementation and shows the `LocalizedError` error pattern.
- New permission: add a TCC service to `PermissionManager` (`Permissions/PermissionManager.swift`) and document it in `docs/PERMISSIONS.md`. The app is **non-sandboxed** (`com.apple.security.app-sandbox=false`) — do not add the sandbox entitlement; this category of app cannot be effectively sandboxed and is rejected by the Mac App Store.
- New global hotkey: register via `HotkeyEngine` (`Hotkeys/HotkeyEngine.swift`); it will request Input Monitoring lazily on first use.

## Repo hygiene

- `graphify-out/` is a generated knowledge-graph artifact from a prior `/graphify` run, **not** source. It is not in `.gitignore` currently — do not commit it.
- No formatter (no SwiftFormat, no swiftlint), no pre-commit, no CI workflow. Strict concurrency is the only enforced style rule.
- `Info.plist` (`App/Info.plist`) is hand-maintained, not auto-generated. `GENERATE_INFOPLIST_FILE: NO` in `project.yml`. If you add a usage description string (e.g. a new `NS*UsageDescription` key), edit the plist directly.
- Entitlements are in `App/Calip.entitlements`. Keep `app-sandbox` off.

## Verification

- There's no `make` target, no `swift build`, no `xcodebuild test`. To verify a code change locally: `scripts/build_and_run.sh --no-launch`. If the build succeeds, the change compiles cleanly under Swift 6 strict concurrency.
- A real run needs the three TCC permissions granted manually the first time (see `docs/PERMISSIONS.md`); there is no headless way to exercise the full feature set.
