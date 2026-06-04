# Calip

Native macOS system-wide measurement and geometry analysis tool. Floating
overlay above every application — pixel-perfect ruler, rectangle, circle,
distance, angle, and magnifier tools for designers, developers, and
engineers.

## Status

**v0.1.0 (Phase 0–7 complete).** All core MVP features implemented and
the app builds, runs, and survives in the macOS app sandbox-free model
with multi-screen overlay, status bar, settings, command palette, six
measurement tools, magnifier with color sampling, snap-to-edge via
Accessibility + Vision, undo/redo history, and exports to PNG / PDF /
SVG / JSON / CSV.

## Requirements

- macOS 15 (Sequoia) or later
- Xcode 26+
- [XcodeGen](https://github.com/yonki/XcodeGen) (`brew install xcodegen`)

## Build & Run

```bash
scripts/build_and_run.sh
```

The first run regenerates `Calip.xcodeproj` from
`project.yml`, then builds and launches the app. Use `--release` for a
release build, `--no-launch` to skip launching.

## Permissions

On first launch the app requests three macOS privacy permissions. Grant
them in **System Settings → Privacy & Security**:

| Permission | Why |
|---|---|
| Screen Recording | Magnifier, color sampling, edge detection |
| Accessibility | Enumerate other apps' window bounds for snap |
| Input Monitoring | Global hotkeys (e.g. ⌃⌥⌘R to toggle the overlay) |

The status bar item (ruler icon) provides access to **Toggle Overlay**,
**Open Settings**, and **Quit**. The **Permissions** window is a
dedicated scene for onboarding.

## What's in the box

| Phase | Status | What |
|---|---|---|
| 0 | ✅ | Project scaffold, multi-screen overlay panels, status bar item, cursor monitor, settings + command palette + permissions windows, glass style tokens |
| 1 | ✅ | PermissionManager, CaptureEngine (ScreenCaptureKit), AccessibilityEngine (AXUIElement), VisionEngine (rectangle detection), SnapEngine (unified) |
| 2 | ✅ | Tool protocol, ToolController, ToolRegistry, Geometry formulas (rect / circle / ellipse / angle / aspect / Ramanujan ellipse circumference) |
| 3 | ✅ | Ruler, Rectangle, Circle, Distance, Angle, Magnifier (live readouts, in-canvas rendering, snap guides) |
| 4 | ✅ | Glassmorphic tool palette, dockable inspector panel, command palette, status pill |
| 5 | ✅ | HotkeyEngine (local + global), HistoryStore (undo/redo, persisted to disk), Exporter (PNG / PDF / SVG / JSON / CSV), App menu commands |
| 6 | ✅ | App menu, menubar, settings scene, glassmorphic polish, multi-display handling |
| 7 | 🟡 | Unit tests scaffolded in `CalipTests/` (XCTest target disabled in pbxproj due to a known xcodegen duplicate swiftmodule issue with host-based unit tests — see `docs/USER_GUIDE.md` for how to re-enable). Sparkle scaffolding ready in `docs/SPARKLE.md`. |

## Architecture

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). Short version:

```
PMPApp (SwiftUI @main)
└─ AppDelegate (NSApplicationDelegate)
   ├─ StatusItem (NSStatusBar, ruler icon)
   ├─ OverlayPanel[]  — one NSPanel per NSScreen, .screenSaver level
   │   └─ OverlayContainerView → NSHostingView → OverlayView
   │        ├─ status pill
   │        ├─ ToolsCanvas (live geometry)
   │        ├─ MagnifierHUD (when magnifier active)
   │        ├─ ToolPalette (top-right)
   │        └─ InspectorPanel (right edge)
   └─ Engines: PermissionManager, CaptureEngine, AccessibilityEngine,
              VisionEngine, SnapEngine, HotkeyEngine, HistoryStore
```

Built with Swift 6.3, strict concurrency, SwiftUI + AppKit, ScreenCaptureKit,
Vision, PDFKit, ImageIO, CoreGraphics, Accelerate. No third-party runtime
dependencies.

## Project layout

```
ruler/
├── project.yml                         XcodeGen spec
├── scripts/
│   ├── build_and_run.sh
│   └── sign_and_notarize.sh            (Developer ID + notarytool)
├── docs/
│   ├── ARCHITECTURE.md
│   ├── PERMISSIONS.md
│   ├── USER_GUIDE.md
│   └── SPARKLE.md                      (auto-update wiring instructions)
├── Calip/
│   ├── App/                            @main, AppDelegate, Info.plist, entitlements
│   ├── Overlay/                        NSPanel, SwiftUI overlay, state, coordinate space
│   │   └── RenderLayers/               ToolsCanvas, MagnifierHUD, CursorCrosshair, EdgeRulers
│   ├── Tools/                          Tool protocol + 10 concrete tools + registry + controller
│   ├── Geometry/                       Measurement, Formulas
│   ├── UI/                             Settings (split per-tab), command palette, palette,
│   │                                   inspector, theme, glass style, app commands
│   ├── Capture/                        ScreenCaptureKit wrapper + color sampler
│   ├── Detection/                      Accessibility + Vision + Snap engines + MouseCapture
│   ├── Permissions/                    PermissionManager + onboarding view/window
│   ├── History/                        HistoryStore with undo/redo
│   ├── Hotkeys/                        HotkeyEngine (local + global monitors)
│   ├── Export/                         PNG / PDF / SVG / JSON / CSV exporters
│   └── Resources/Assets.xcassets/      AccentColor (icon deferred to v1.x)
├── CalipTests/           (XCTest unit tests, see note in Phase 7)
└── README.md
```

## Verification

```bash
xcodebuild -project Calip.xcodeproj \
  -scheme Calip \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath build \
  build
```

`build_and_run.sh` will launch the resulting `.app` automatically.

## Known limitations

- App icon placeholder (asset catalog has the slot but no PNGs yet —
  designer hand-off pending)
- Test target disabled due to xcodegen bug with host-based unit tests
  emitting a duplicate swiftmodule; tests are scaffolded in
  `CalipTests/` and re-enable by following the pattern
  Xcode generates for a "macOS App + Unit Tests" project
- No Sparkle auto-updates wired (scaffolding in `docs/SPARKLE.md`)
- Drag-to-create doesn't have rotation handles yet (ruler rotation via
  <kbd>R</kbd> key only)
- Custom hotkey rebinding not exposed in Settings (defaults are correct
  but not editable)

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

Copyright © 2026 Calip.

