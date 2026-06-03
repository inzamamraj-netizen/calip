# Permissions

Calip needs three macOS privacy permissions. Each is requested
lazily the first time it's needed; until granted, the corresponding feature is
degraded (e.g. the magnifier shows the unsampled cursor location only).

## Screen Recording

- **Service:** `kTCCServiceScreenCapture`
- **Required for:** Magnifier, color sampler, edge detection (Phase 1+).
- **API:** `CGRequestScreenCaptureAccess()` (Phase 1 will call this on
  onboarding; Phase 0 just lets the user grant it manually).
- **Granted in:** System Settings → Privacy & Security → Screen Recording.
- **Note:** As of macOS 15 / 26, `ScreenCaptureKit` captures the composited
  framebuffer regardless of `NSWindow.sharingType` or legacy `CGShieldingWindowLevel`
  flags. Our overlay uses a transparent `NSPanel` at `.screenSaver` level, which
  is not part of any other window's captured content because we don't capture
  the overlay panel itself.

## Accessibility

- **Service:** `kTCCServiceAccessibility`
- **Required for:** Enumerating other apps' window bounds and child UI
  elements (for edge snap). Without it, the app still works but only snaps to
  the primary screen bounds.
- **API:** `AXIsProcessTrustedWithOptions({ kAXTrustedCheckOptionPrompt: true })`
  in the permission manager (Phase 1).
- **Granted in:** System Settings → Privacy & Security → Accessibility.
- **Note:** Phase 0 already triggers this permission the moment
  `NSEvent.addLocalMonitorForEvents` runs, which is why a TCC prompt is logged
  at first launch.

## Input Monitoring

- **Service:** `kTCCServiceListenEvent` (Input Monitoring)
- **Required for:** Global hotkeys (e.g. ⌃⌥⌘R to toggle View / Measure mode, ⌃⌥⌘T to show / hide the overlay)
  Phase 4. Phase 0 doesn't register any global monitors, so this prompt won't
  appear until hotkey rebinding is implemented.
- **API:** `NSEvent.addGlobalMonitorForEvents(matching:handler:)`.
- **Granted in:** System Settings → Privacy & Security → Input Monitoring.

## App Sandbox

The app is **not sandboxed** (`com.apple.security.app-sandbox=false`).
Screen-measurement apps cannot be effectively sandboxed because the very
features they provide require crossing process boundaries (Accessibility,
screen capture). The Mac App Store routinely rejects this category. We ship
via **Developer ID** with the **Hardened Runtime** enabled, and
**notarization** via `xcrun notarytool` for Gatekeeper.
