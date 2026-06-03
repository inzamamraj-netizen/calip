import AppKit
@preconcurrency import CoreGraphics
@preconcurrency import CoreFoundation
import ApplicationServices
import os.log

/// Screen-wide mouse capture via a CoreGraphics event tap.
///
/// When `OverlayState.shared.isMeasureMode` is true, the tap intercepts
/// left-mouse down / dragged / up events, converts their location to
/// **screen-local** points (the `Tool` protocol's coordinate contract;
/// see `Tools/Tool.swift`) for the screen containing the cursor, and
/// dispatches them to the active measurement tool. The events are then
/// **swallowed** so they do not pass through to the apps underneath
/// the cursor — the user is "inside" measurement mode.
///
/// When measure mode is off, all events pass through to the normal
/// window server, so the user can interact with their computer as
/// usual. The pill window is always exempt: clicks on the pill's
/// frame are passed through so the user can still click pill
/// buttons while measure mode is on.
///
/// Esc exits measure mode regardless of which app is frontmost.
///
/// Requires **Accessibility** permission, which is requested by
/// `PermissionManager.requestAccessibility()`. If permission is not
/// granted, the tap is not installed and `install()` logs a single
/// error.
@MainActor
final class MouseCapture {
    static let shared = MouseCapture()

    private let logger = Logger(subsystem: "com.calip.app", category: "MouseCapture")
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private init() {}

    var isInstalled: Bool { tap != nil }

    func install() {
        guard tap == nil else { return }

        let eventsOfInterest: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        // The callback runs on the run loop we attach the source to
        // (main run loop, below). The C trampoline stays on the main
        // thread, so we can `MainActor.assumeIsolated` to access
        // @MainActor state without a thread-hop.
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }
            let capture = Unmanaged<MouseCapture>.fromOpaque(userInfo).takeUnretainedValue()
            return capture.handle(type: type, event: event)
        }

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventsOfInterest,
            callback: callback,
            userInfo: userInfo
        ) else {
            logger.error("""
                Failed to create CGEvent tap. Grant Accessibility in \
                System Settings → Privacy & Security → Accessibility, \
                then relaunch the app.
                """)
            return
        }

        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        self.tap = port
        self.runLoopSource = source
        logger.info("Mouse capture tap installed")
    }

    func uninstall() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
    }

    // MARK: - C callback

    /// Called by the C trampoline on the main run loop. Returns
    /// `Unmanaged.passUnretained(event)` to let the event through,
    /// or `nil` to swallow it.
    private nonisolated func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // The CGEvent tap can be silently disabled by the system if it
        // holds events too long. Re-enable and pass through; the next
        // event will be re-evaluated.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let port = MainActor.assumeIsolated { self.tap }
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        // Esc clears EVERYTHING on screen and exits measure mode, regardless
        // of where it was pressed: the active tool's live geometry is reset,
        // all committed measurements are removed, and measure mode (with its
        // crosshair / edge rulers) is switched off — so the screen shows
        // nothing. The key event is still passed through so the frontmost app
        // can also handle it (e.g. cancel a drag).
        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if keyCode == 53 {  // kVK_Escape
                MainActor.assumeIsolated {
                    OverlayState.shared.isMeasureMode = false
                    OverlayState.shared.measurements.removeAll()
                    ToolControllerForState.shared.controller.current?.reset()
                }
            }
            return Unmanaged.passUnretained(event)
        }

        return MainActor.assumeIsolated { self.handleIsolated(event: event) }
    }

    @MainActor
    private func handleIsolated(event: CGEvent) -> Unmanaged<CGEvent>? {
        // Pass through if measure mode is off.
        guard OverlayState.shared.isMeasureMode else {
            return Unmanaged.passUnretained(event)
        }

        // Find the NSScreen containing the cursor and convert to the
        // screen-local coord system expected by the `Tool` protocol.
        // The pill-frame check used to live here but has been moved
        // below — see comment on the pill branch.
        //
        // `CGEvent.location` is in the CoreGraphics *display* coordinate
        // system: origin at the top-left of the main display, Y-down.
        // The `Tool` protocol (and `CoordinateSpace`, `NSScreen.frame`,
        // and `NSEvent.mouseLocation`) all use the Cocoa coordinate
        // system: origin at the bottom-left of the main display, Y-up.
        // Without this flip, every click registers with the cursor's
        // vertical position mirrored around the screen midline, so a
        // click near the top draws geometry near the bottom and vice
        // versa. (`AppDelegate.startCursorPolling` is unaffected because
        // it reads `NSEvent.mouseLocation`, which is already in Cocoa.)
        let cg = event.location
        let mainHeight = NSScreen.main?.frame.height ?? 0
        let global = CGPoint(x: cg.x, y: mainHeight - cg.y)
        guard let screen = CoordinateSpace.screen(at: global) else {
            return Unmanaged.passUnretained(event)
        }
        let local = CoordinateSpace.local(in: screen, from: global)
        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
        let controller = ToolControllerForState.shared.controller
        // Defensive: activate the selected tool if the controller is
        // empty (e.g. user pressed the toggle before picking a tool).
        if controller.current == nil {
            ToolRegistry.shared.activate(OverlayState.shared.selectedTool)
        }

        switch event.type {
        case .leftMouseDown:
            // Pass through clicks that land on the pill, so the user
            // can still use the pill's buttons (tool select, measure
            // toggle, etc.) while measure mode is on. Done here rather
            // than at the top of the function so we still get a
            // screen for the coordinate conversion — pill clicks
            // always happen on a real screen, so this never falls
            // through to "return pass-through" with no screen.
            if isOnPill(global) {
                return Unmanaged.passUnretained(event)
            }
            logger.debug("down global=\(String(format: "%.1f,%.1f", global.x, global.y), privacy: .public) screen=\(screen.localizedName, privacy: .public) screenFrame=\(NSStringFromRect(screen.frame), privacy: .public) local=\(String(format: "%.1f,%.1f", local.x, local.y), privacy: .public)")
            controller.dispatch(.down(local, modifiers))
            OverlayState.shared.isDragging = true
            return nil
        case .leftMouseDragged:
            if isOnPill(global) {
                return Unmanaged.passUnretained(event)
            }
            controller.dispatch(.drag(local, modifiers))
            return nil
        case .leftMouseUp:
            if isOnPill(global) {
                return Unmanaged.passUnretained(event)
            }
            controller.dispatch(.up(local, modifiers))
            OverlayState.shared.isDragging = false
            return nil
        case .mouseMoved:
            // Dispatch a move to the tool so the live geometry follows
            // the cursor. NEVER swallow move events — apps underneath
            // must still see hover / trackpad motion.
            controller.dispatch(.move(local))
            return Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// True if a global point lies inside the control pill window. The
    /// pill is the only interactive element of the overlay; clicks on it
    /// pass through the CGEvent tap so the underlying NSButton can fire.
    private func isOnPill(_ global: CGPoint) -> Bool {
        guard let pillFrame = ControlPillWindow.shared.frame as CGRect? else {
            return false
        }
        return pillFrame.contains(global)
    }
}
