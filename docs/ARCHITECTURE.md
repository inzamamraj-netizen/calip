# Calip — Architecture

## Process model

A single macOS app bundle (`Calip.app`) containing:

- **PMPApp** (SwiftUI `@main`) — sets up the `Settings` scene and a window for
  the command palette. All other windows are managed by `AppDelegate`.
- **AppDelegate** — owns the long-lived overlay panels, status bar item, mouse
  tracker, and screen-reconfiguration observer. Lives for the entire process
  lifetime.

We deliberately use `NSApplicationDelegateAdaptor` rather than pure SwiftUI
lifecycle because:
1. The overlay needs `NSPanel` with `.screenSaver` level and
   `.fullScreenAuxiliary` collection behavior, neither expressible from
   SwiftUI's `Window` / `WindowGroup` scenes.
2. We need a per-screen panel, created on every screen configuration change —
   driven by `NSApplication.didChangeScreenParametersNotification`.
3. Global event monitoring (`NSEvent.addLocalMonitorForEvents`) requires
   AppKit ownership.

## Window hierarchy

```
NSScreen #1
└─ OverlayPanel (NSPanel) — .screenSaver level, fullScreenAuxiliary
   └─ contentView (NSView, transparent)
      └─ NSHostingView<AnyView> (autoresizing)
         └─ OverlayView (SwiftUI)
            ├─ hit region (Color.clear + onContinuousHover)
            └─ status pill (Phase 0 only; tools land in Phase 2+)

NSScreen #2
└─ OverlayPanel (separate NSPanel) …

NSStatusBar
└─ NSStatusItem (ruler icon, menu: Toggle / Settings / Quit)
```

## Concurrency

- Swift 6 strict concurrency is enabled.
- `OverlayState` is `@MainActor @Observable`. All UI mutations happen on the
  main actor.
- Engines that do async work (capture, vision, accessibility) are actors and
  post results back to main via `Task { @MainActor in … }`.
- `NSEvent` monitor closures run on the main thread; we forward to
  `OverlayState` via a `Task` to satisfy the `@MainActor` requirement.

## Permissions

Three TCC services are required, requested lazily:

| Service | Triggered by | Granted in |
|---|---|---|
| Screen Recording | `CGRequestScreenCaptureAccess()` or first `SCStream` (Phase 1) | System Settings → Privacy & Security |
| Accessibility | First `NSEvent` global monitor or first `AXUIElement` copy (Phase 1) | Privacy & Security → Accessibility |
| Input Monitoring | First `NSEvent.addGlobalMonitorForEvents` call (Phase 4) | Privacy & Security → Input Monitoring |

The app is non-sandboxed (`com.apple.security.app-sandbox=false`) because
screen-measurement functionality is fundamentally at odds with the sandbox.
The hardened runtime is enabled; final public builds will be notarized with
`xcrun notarytool` and signed with Developer ID.

## Coordinate spaces

- `NSScreen.frame` is in **points** with origin at the **bottom-left of the
  primary display**, growing up-and-right across all screens.
- `NSEvent.mouseLocation` uses the same convention.
- `ScreenCaptureKit` frame buffers are in **pixels** (Y-down) at the display's
  `backingScaleFactor` (1× for non-Retina, 2× or 3× for Retina).
- `CoordinateSpace` (Overlay/) centralizes all conversions. Measurements are
  stored in points; conversions to other units go through `UnitSystem` (UI/),
  which uses 72 points = 1 inch as the baseline.

## Phase roadmap

- ✅ **Phase 0** — Xcode project, multi-screen overlay panels, status bar item,
  cursor monitor, settings scene, command palette window, glass style tokens.
- ⏭ **Phase 1** — Permission manager + onboarding, screen-capture engine
  (ScreenCaptureKit), accessibility engine (AXUIElement).
- ⏭ **Phase 2** — Tool protocol, ToolRegistry, Canvas-based render layers.
- ⏭ **Phase 3** — Ruler, rectangle, circle, distance, angle, magnifier tools.
- ⏭ **Phase 4** — Glassmorphic tool palette, dockable inspector, command
  palette actions, theme system.
- ⏭ **Phase 5** — Hotkey engine, history store, settings bindings, export
  engine (PNG / PDF / SVG / JSON / CSV).
- ⏭ **Phase 6** — Polish, menu bar item menu, accessibility, performance pass.
- ⏭ **Phase 7** — Tests, docs, Sparkle integration, signing & notarization.

## Source map

```
Calip/
├── App/
│   ├── PMPApp.swift              @main, Settings scene
│   ├── AppDelegate.swift         status bar, overlay panels, mouse monitor
│   ├── Info.plist
│   └── Calip.entitlements
├── Overlay/
│   ├── OverlayPanel.swift        NSPanel subclass
│   ├── OverlayContainerView.swift  NSView hosting SwiftUI
│   ├── OverlayView.swift         root SwiftUI overlay view (status pill)
│   ├── OverlayState.swift        @Observable central state
│   └── CoordinateSpace.swift     multi-display point/pixel math
├── UI/
│   ├── SettingsRootView.swift    Settings scene contents
│   ├── CommandPaletteWindow.swift
│   ├── ToolKind.swift            enum: ruler / rectangle / circle / …
│   ├── UnitSystem.swift          px / pt / in / mm / cm / pc
│   ├── Theme.swift               dark / light / auto / minimal
│   └── GlassStyle.swift          glassCard / glassPill modifiers
└── Resources/
    └── Assets.xcassets/          AccentColor (icon deferred to v1.x)
```
