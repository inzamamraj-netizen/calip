import AppKit
import SwiftUI
import os.log

/// A small, draggable, resizable floating window that combines the tool
/// palette, status readout, and a measurement handle. It is the only
/// clickable element of the overlay; clicks anywhere else pass through to
/// apps underneath (XScope-style).
@MainActor
final class ControlPillWindow: NSPanel {
    static let shared = ControlPillWindow()

    private let logger = Logger(subsystem: "com.calip.app", category: "Pill")
    let content = PillContentView()

    /// Width of the collapsed "puck" that shows the first three tool icons.
    static let collapsedWidth: CGFloat = 104
    /// Expanded bar width. Two snug widths: the magnifier shows extra zoom
    /// buttons, so the pill is a touch wider for it. (The cursor readout that
    /// used to fill slack was removed, so these are tight to the content.)
    static func expandedWidth(forZoom: Bool) -> CGFloat { forZoom ? 442 : 388 }
    /// The expanded width currently in effect (updated by `setExpandedWidth`).
    private(set) var currentExpandedWidth: CGFloat = 388
    /// The frame the pill occupies when expanded (the user's chosen size).
    /// Captured on the collapse edge so expanding restores it.
    private var expandedFrame: NSRect = .zero
    /// True while shrunk to the puck. Hovering expands; mouse-exit collapses.
    private(set) var isCollapsed = false
    /// Suppresses frame persistence while animating collapse/expand — those
    /// intermediate frames are derived, not the user's chosen geometry.
    fileprivate var isAnimatingCollapse = false

    private init() {
        let defaults = UserDefaults.standard
        var frame = Self.loadFrame(from: defaults) ?? NSRect(x: 200, y: 200, width: currentExpandedWidth, height: 60)
        // The expanded pill width is driven by content (see setExpandedWidth);
        // only the position is restored.
        frame.size.width = currentExpandedWidth
        frame.size.height = max(min(frame.size.height, 96), 52)
        super.init(
            contentRect: frame,
            styleMask: [.titled, .resizable, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // Pill sits at .screenSaver (1000) — the same level as the
        // overlay panels. Both windows share the level, so the most
        // recently `orderFront`'d window wins within it; the pill is
        // created after the overlay in `OverlayCoordinator.install()`,
        // so it stacks on top and reliably receives clicks even when
        // measure mode is on and the user is clicking the Measure
        // button. Using the same level (not 1001+) avoids the macOS
        // 14+ compositor drop on windows above the screen-saver range.
        self.level = .screenSaver
        self.isMovableByWindowBackground = true
        self.title = "Calip"
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.becomesKeyOnlyIfNeeded = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.minSize = NSSize(width: 120, height: 52)
        self.maxSize = NSSize(width: 760, height: 96)
        self.allowsToolTipsWhenApplicationIsInactive = true
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true

        // No window chrome — the pill is a floating control, not a document
        // window. Hide the traffic-light buttons so they don't collide with
        // the collapsed puck. (The pill is shown/hidden via the menu-bar item
        // and ⌃⌥⌘P, not a close button.)
        self.standardWindowButton(.closeButton)?.isHidden = true
        self.standardWindowButton(.miniaturizeButton)?.isHidden = true
        self.standardWindowButton(.zoomButton)?.isHidden = true

        content.frame = NSRect(x: 0, y: 0, width: frame.width, height: frame.height)
        content.autoresizingMask = [.width, .height]
        self.contentView = content

        self.delegate = PillWindowDelegate.shared

        orderFrontRegardless()
        makeKey()
        logger.info("Pill installed at \(NSStringFromRect(self.frame), privacy: .public) level=\(self.level.rawValue, privacy: .public) styleMask=\(self.styleMask.rawValue, privacy: .public)")

        // Start expanded (full bar) on first launch so the user sees all the
        // controls. It collapses to the puck the first time the mouse leaves,
        // and expands again on hover thereafter.
        expandedFrame = self.frame
    }

    func toggle() {
        if isVisible { orderOut(nil) } else { orderFrontRegardless() }
        logger.info("Pill \(self.isVisible ? "shown" : "hidden", privacy: .public)")
    }

    /// Animates between the full pill and the collapsed puck. Driven by the
    /// content view's hover tracking (`mouseEntered`/`mouseExited`).
    func setCollapsed(_ collapsed: Bool, animated: Bool = true) {
        guard collapsed != isCollapsed else { return }
        isCollapsed = collapsed
        content.isCollapsed = collapsed

        let target: NSRect
        if collapsed {
            // Remember the expanded geometry, then shrink left-aligned so the
            // puck stays where the bar's left edge was.
            expandedFrame = frame
            minSize = NSSize(width: Self.collapsedWidth, height: 52)
            target = NSRect(x: frame.minX, y: frame.minY,
                            width: Self.collapsedWidth, height: frame.height)
        } else {
            minSize = NSSize(width: 104, height: 52)
            target = NSRect(x: frame.minX, y: frame.minY,
                            width: currentExpandedWidth, height: frame.height)
        }

        isAnimatingCollapse = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = animated ? 0.16 : 0
            ctx.allowsImplicitAnimation = true
            animator().setFrame(target, display: true)
        }, completionHandler: { [weak self] in
            self?.isAnimatingCollapse = false
            self?.content.needsLayout = true
        })
        content.needsLayout = true
    }

    /// Sets the expanded pill width (the content width for the active tool).
    /// Records it so collapse/expand uses the right target, and resizes live
    /// when currently expanded and settled. Driven by the content view's
    /// 15 Hz refresh, so it always runs after the window is attached.
    func setExpandedWidth(_ w: CGFloat) {
        currentExpandedWidth = w
        guard !isCollapsed, !isAnimatingCollapse, abs(frame.width - w) > 0.5 else { return }
        var f = frame
        f.size.width = w
        setFrame(f, display: true)
    }


    /// Latest hex sampled at the cursor by the pill's 15Hz refresh.
    /// nil when measure mode is off or the capture engine is still
    /// warming up. Read by the ⌃⌥⌘⇧C "copy color" hotkey so the user
    /// can grab the hex without re-activating the magnifier.
    static var lastSampledHex: String? { shared.content.lastSampledHex }

    private static let frameKey = "pmp.pill.frame"

    private static func loadFrame(from defaults: UserDefaults) -> NSRect? {
        guard let str = defaults.string(forKey: frameKey) else { return nil }
        let parts = str.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 4 else { return nil }
        return NSRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
    }

    fileprivate static func saveFrame(_ frame: NSRect) {
        let s = "\(frame.origin.x),\(frame.origin.y),\(frame.size.width),\(frame.size.height)"
        UserDefaults.standard.set(s, forKey: frameKey)
    }
}

@MainActor
private final class PillWindowDelegate: NSObject, NSWindowDelegate {
    static let shared = PillWindowDelegate()
    func windowDidMove(_ notification: Notification) {
        guard let w = notification.object as? ControlPillWindow,
              !w.isCollapsed, !w.isAnimatingCollapse else { return }
        ControlPillWindow.saveFrame(w.frame)
    }
    func windowDidResize(_ notification: Notification) {
        guard let w = notification.object as? ControlPillWindow,
              !w.isCollapsed, !w.isAnimatingCollapse else { return }
        ControlPillWindow.saveFrame(w.frame)
    }
}

// MARK: - Pill content view

/// The AppKit view that fills the pill window. Draws the glass background,
/// tool buttons, status readout, and the screen-wide "Measure" toggle.
/// All hit-testing and event handling for the toggle is done here;
/// screen-wide mouse input goes through `MouseCapture`, not the pill.
@MainActor
final class PillContentView: NSView {
    private let logger = Logger(subsystem: "com.calip.app", category: "PillContent")

    private var toolButtons: [ToolKind: NSButton] = [:]
    private let statusLabel = NSTextField(labelWithString: "")
    private let colorSwatch = NSView()
    private let colorSwatchLayer = CAShapeLayer()
    private let measureToggle = NSButton()
    private let snapButton = NSButton()
    private let rulerToggleButton = NSButton()
    private let zoomOutButton = NSButton()
    private let zoomInButton = NSButton()
    private let leftDivider = CALayer()
    private let bgLayer = CAShapeLayer()
    /// Latest sampled hex from the pill's 15Hz refresh. nil when no capture
    /// frame is available yet. Read by the ⌃⌥⌘⇧C "copy color" hotkey so
    /// the user can grab the hex without re-activating the magnifier.
    private(set) var lastSampledHex: String?

    /// When true the view lays out as the collapsed puck (active tool icon
    /// only). Set by `ControlPillWindow.setCollapsed`.
    var isCollapsed = false {
        didSet { guard oldValue != isCollapsed else { return }; needsLayout = true }
    }

    private var cursorTimer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = .clear
        buildSubviews()
        startCursorTimer()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Hover tracking (collapse / expand)

    /// True once the cursor has been over the pill at least once. Until then
    /// the pill stays fully expanded (so it shows everything on first launch);
    /// after the first hover, leaving the pill collapses it to the puck.
    private var hoverEngaged = false

    /// Reconciles the collapsed/expanded state against the *live* cursor
    /// position every refresh tick (15 Hz). This is deliberately poll-based
    /// rather than `mouseEntered`/`mouseExited`: the window resizes during the
    /// collapse/expand animation, which rebuilds the tracking area mid-flight
    /// and routinely drops an enter or exit event — leaving the pill stuck
    /// expanded or stuck as a puck. Polling the real frame each tick can never
    /// get stuck: at worst it self-corrects on the next 66 ms tick.
    private func reconcileHoverState() {
        guard let win = window as? ControlPillWindow else { return }
        // Don't fight an in-flight animation; the next tick reconciles.
        if win.isAnimatingCollapse { return }
        // While measure mode is ON, keep the pill fully expanded so the
        // Measure toggle (and tools) stay visible and clickable. Otherwise the
        // user would have to hover the collapsed puck open and hit a tiny
        // button while the event tap is intercepting clicks — effectively
        // trapping them in measure mode. (Esc also exits, via MouseCapture.)
        if OverlayState.shared.isMeasureMode {
            hoverEngaged = true
            win.setCollapsed(false)
            return
        }
        // A few points of slop so the edge isn't a knife-edge to hover.
        let inside = win.frame.insetBy(dx: -3, dy: -3).contains(NSEvent.mouseLocation)
        if inside { hoverEngaged = true }
        // Stay fully expanded until the user has hovered at least once.
        guard hoverEngaged else { return }
        win.setCollapsed(!inside)
    }

    private func buildSubviews() {
        // Background
        bgLayer.fillColor = NSColor(white: 0.12, alpha: 0.72).cgColor
        bgLayer.strokeColor = NSColor(white: 1, alpha: 0.12).cgColor
        bgLayer.lineWidth = 0.5
        layer?.addSublayer(bgLayer)

        // Tool buttons
        for kind in ToolKind.allCases {
            let b = NSButton(title: "", target: self, action: #selector(toolClicked(_:)))
            b.bezelStyle = .recessed
            b.isBordered = false
            b.image = NSImage(systemSymbolName: kind.symbolName, accessibilityDescription: kind.label)
            b.image?.isTemplate = true
            b.tag = ToolKind.allCases.firstIndex(of: kind) ?? 0
            b.toolTip = kind.label
            b.translatesAutoresizingMaskIntoConstraints = false
            addSubview(b)
            toolButtons[kind] = b
        }

        // Status label
        statusLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .regular)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.backgroundColor = .clear
        statusLabel.drawsBackground = false
        statusLabel.isBezeled = false
        statusLabel.isEditable = false
        statusLabel.isSelectable = false
        statusLabel.lineBreakMode = .byTruncatingTail
        addSubview(statusLabel)

        // Color swatch (always-on, populated by refresh() from
        // CaptureEngine.sampleColor). Hidden when no frame is available
        // yet (capture warming up, or measure mode off). The 0.5pt
        // border keeps the swatch visible when the sampled color
        // happens to be black or very dark.
        colorSwatch.wantsLayer = true
        colorSwatchLayer.fillColor = NSColor.darkGray.cgColor
        colorSwatchLayer.strokeColor = NSColor(white: 1, alpha: 0.45).cgColor
        colorSwatchLayer.lineWidth = 0.5
        colorSwatch.layer?.addSublayer(colorSwatchLayer)
        colorSwatch.isHidden = true
        addSubview(colorSwatch)
        // Click-to-open-Privacy-Settings when the label is showing the
        // Accessibility warning. The gesture is a no-op otherwise because
        // `statusLabelClicked` only opens settings when the warning text
        // is currently displayed.
        let click = NSClickGestureRecognizer(target: self, action: #selector(statusLabelClicked))
        statusLabel.addGestureRecognizer(click)

        // Measure toggle (replaces the old draggable handle). A standard
        // NSButton that flips OverlayState.shared.isMeasureMode on click.
        measureToggle.bezelStyle = .recessed
        measureToggle.isBordered = false
        measureToggle.setButtonType(.toggle)
        measureToggle.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "Measure")
        measureToggle.image?.isTemplate = true
        measureToggle.target = self
        measureToggle.action = #selector(measureToggleClicked(_:))
        measureToggle.toolTip = "Click anywhere on the screen to measure (⌃⌥⌘Space)"
        measureToggle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(measureToggle)

        // Divider between the tool buttons and the option toggles.
        leftDivider.backgroundColor = NSColor(white: 1, alpha: 0.12).cgColor
        layer?.addSublayer(leftDivider)

        // Option toggles: snap-to-edge and edge rulers. Previously only
        // reachable via the (unmounted) SwiftUI palette or hotkeys.
        configureIconButton(snapButton, symbol: "dot.scope",
                            action: #selector(snapClicked), tip: "Snap to edges (⌘⇧S)")
        configureIconButton(rulerToggleButton, symbol: "ruler",
                            action: #selector(edgeRulerClicked), tip: "Edge rulers")

        // Magnifier zoom controls — only shown when a zoom-capable tool
        // (magnifier) is active.
        configureIconButton(zoomOutButton, symbol: "minus.magnifyingglass",
                            action: #selector(zoomOutClicked), tip: "Zoom out")
        configureIconButton(zoomInButton, symbol: "plus.magnifyingglass",
                            action: #selector(zoomInClicked), tip: "Zoom in")

        layoutSubviews()
    }

    private func configureIconButton(_ b: NSButton, symbol: String, action: Selector, tip: String) {
        b.bezelStyle = .recessed
        b.isBordered = false
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        b.image?.isTemplate = true
        b.target = self
        b.action = action
        b.toolTip = tip
        b.translatesAutoresizingMaskIntoConstraints = false
        addSubview(b)
    }

    override func layout() {
        super.layout()
        // Only update the background shape here. DO NOT call buildSubviews()
        // from layout() — that resets subview frames, which dirties layout,
        // which calls layout() again, causing a 300-iteration layout loop
        // that prevents the window from ever rendering.
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        bgLayer.path = path.cgPath
        bgLayer.frame = bounds
        layoutSubviews()
    }

    /// Re-positions subviews when the pill is resized. Safe to call from
    /// layout() because it only sets frames, doesn't add/remove subviews.
    private func layoutSubviews() {
        if isCollapsed { layoutCollapsed(); return }

        // Expanded: undo any hiding done by the collapsed layout. (Color
        // swatch visibility is owned by refresh(), so it's left alone.)
        for (_, b) in toolButtons { b.isHidden = false }
        statusLabel.isHidden = false
        measureToggle.isHidden = false
        snapButton.isHidden = false
        rulerToggleButton.isHidden = false
        leftDivider.isHidden = false

        let pad: CGFloat = 10
        let buttonSize: CGFloat = 24
        let buttonGap: CGFloat = 1
        let toggleSize: CGFloat = 24
        let swatchSize: CGFloat = 14
        let swatchGap: CGFloat = 6
        let midY = bounds.height / 2

        func centerY(_ size: CGFloat) -> CGFloat { (bounds.height - size) / 2 }

        var x: CGFloat = pad
        for kind in ToolKind.allCases {
            guard let b = toolButtons[kind] else { continue }
            b.frame = NSRect(x: x, y: centerY(buttonSize), width: buttonSize, height: buttonSize)
            x += buttonSize + buttonGap
        }

        // Divider.
        x += 6
        leftDivider.frame = CGRect(x: x, y: midY - 9, width: 1, height: 18)
        x += 7

        // Option toggles.
        snapButton.frame = NSRect(x: x, y: centerY(buttonSize), width: buttonSize, height: buttonSize)
        x += buttonSize + buttonGap
        rulerToggleButton.frame = NSRect(x: x, y: centerY(buttonSize), width: buttonSize, height: buttonSize)
        x += buttonSize + buttonGap

        // Zoom controls — only for the magnifier (the pill widens to fit them,
        // see `expandedWidth(forZoom:)`).
        let showZoom = OverlayState.shared.selectedTool == .magnifier
        zoomOutButton.isHidden = !showZoom
        zoomInButton.isHidden = !showZoom
        if showZoom {
            x += 6
            zoomOutButton.frame = NSRect(x: x, y: centerY(buttonSize), width: buttonSize, height: buttonSize)
            x += buttonSize + buttonGap
            zoomInButton.frame = NSRect(x: x, y: centerY(buttonSize), width: buttonSize, height: buttonSize)
            x += buttonSize
        }
        x += 8

        // Measure toggle pinned to the right edge; color swatch just left of it.
        // (The cursor X/Y/px readout that used to fill this area was removed.)
        let measureX = bounds.width - pad - toggleSize
        measureToggle.frame = NSRect(x: measureX, y: centerY(toggleSize), width: toggleSize, height: toggleSize)
        let swatchX = measureX - swatchGap - swatchSize
        colorSwatch.frame = NSRect(x: swatchX, y: centerY(swatchSize), width: swatchSize, height: swatchSize)
        colorSwatchLayer.path = NSBezierPath(roundedRect: CGRect(x: 0, y: 0, width: swatchSize, height: swatchSize), xRadius: 3, yRadius: 3).cgPath
        colorSwatchLayer.frame = CGRect(x: 0, y: 0, width: swatchSize, height: swatchSize)

        // Accessibility warning (rare) fills the gap between the controls and
        // the swatch when shown.
        if !statusLabel.isHidden {
            statusLabel.frame = NSRect(x: x, y: centerY(28), width: max(40, swatchX - x - 6), height: 28)
        }
    }

    /// Collapsed "puck" layout: the first three tool icons, centered;
    /// everything else hidden. The active tool (if among the three) stays
    /// highlighted via `refresh()`'s tint pass.
    private func layoutCollapsed() {
        let size: CGFloat = 24
        let gap: CGFloat = 4
        let firstThree = Array(ToolKind.allCases.prefix(3))

        for (kind, b) in toolButtons {
            b.isHidden = !firstThree.contains(kind)
        }
        let totalW = CGFloat(firstThree.count) * size + CGFloat(firstThree.count - 1) * gap
        var x = (bounds.width - totalW) / 2
        for kind in firstThree {
            guard let b = toolButtons[kind] else { continue }
            b.frame = NSRect(x: x, y: (bounds.height - size) / 2, width: size, height: size)
            x += size + gap
        }

        statusLabel.isHidden = true
        colorSwatch.isHidden = true
        measureToggle.isHidden = true
        snapButton.isHidden = true
        rulerToggleButton.isHidden = true
        zoomInButton.isHidden = true
        zoomOutButton.isHidden = true
        leftDivider.isHidden = true
    }

    @objc private func toolClicked(_ sender: NSButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < ToolKind.allCases.count else { return }
        let kind = ToolKind.allCases[idx]
        ToolRegistry.shared.activate(kind)
    }

    private func startCursorTimer() {
        cursorTimer?.invalidate()
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 1.0/15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        if let t = cursorTimer { RunLoop.main.add(t, forMode: .common) }
    }

    private func refresh() {
        let state = OverlayState.shared
        let tool = state.selectedTool

        // Keep the puck/expanded state in sync with the live cursor position.
        reconcileHoverState()
        // Drive the expanded pill to the snug width for the active tool (wider
        // for the magnifier's zoom buttons). Runs every tick after the window
        // is attached, so it's reliable where a layout-time resize wasn't.
        (window as? ControlPillWindow)?
            .setExpandedWidth(ControlPillWindow.expandedWidth(forZoom: tool == .magnifier))

        // Sample the pixel under the cursor for the always-on color swatch.
        // CaptureEngine.sampleColor returns nil until SCK has delivered its
        // first frame (typically 50-200ms after start). We keep the swatch
        // hidden during that warmup so the user doesn't see a stale default.
        if state.isMeasureMode, let sample = CaptureEngine.shared.sampleColor(at: state.cursorGlobal) {
            colorSwatchLayer.fillColor = sample.color.cgColor
            colorSwatch.isHidden = isCollapsed
            lastSampledHex = sample.rgbaHex
        } else {
            colorSwatch.isHidden = true
            lastSampledHex = nil
        }

        // If Measure mode is on but the screen-wide CGEvent tap isn't
        // installed, every click is passing through to apps underneath
        // and tools never receive input — nothing draws. The pill shows
        // a clearly clickable warning in the status area, which opens
        // Privacy & Security settings so the user can grant Accessibility
        // and tap install retries automatically.
        let needsAccessibility = state.isMeasureMode && !MouseCapture.shared.isInstalled
        if needsAccessibility {
            // The only thing the status area shows: a clickable warning when
            // clicks are passing through because Accessibility isn't granted.
            statusLabel.stringValue = "⚠︎ Grant Accessibility →"
            statusLabel.textColor = .systemOrange
            statusLabel.toolTip = "Clicks pass through to apps because Accessibility isn't granted. Click to open Privacy & Security."
            statusLabel.isHidden = isCollapsed
        } else {
            // The cursor X/Y/px readout was noise — removed. Keep the label
            // empty/hidden so the pill stays clean.
            statusLabel.stringValue = ""
            statusLabel.toolTip = nil
            statusLabel.isHidden = true
        }
        for (kind, btn) in toolButtons {
            btn.contentTintColor = (kind == tool) ? .controlAccentColor : .secondaryLabelColor
        }
        // Option toggle states.
        snapButton.contentTintColor = state.snapEnabled ? .controlAccentColor : .secondaryLabelColor
        rulerToggleButton.contentTintColor = (state.isMeasureMode && state.showEdgeRulers) ? .controlAccentColor : .secondaryLabelColor
        zoomInButton.contentTintColor = .secondaryLabelColor
        zoomOutButton.contentTintColor = .secondaryLabelColor
        measureToggle.state = state.isMeasureMode ? .on : .off
        measureToggle.contentTintColor = state.isMeasureMode ? .controlAccentColor : .secondaryLabelColor

        // Relayout when the active tool changes (zoom controls appear for the
        // magnifier) or when the Accessibility warning appears/disappears (its
        // slot widens the pill), not on every tick.
        let warn = !statusLabel.isHidden
        if lastLaidOutTool != tool || lastWarnShown != warn {
            lastLaidOutTool = tool
            lastWarnShown = warn
            needsLayout = true
        }
    }

    /// Tracks whether the Accessibility-warning slot was shown at last layout,
    /// so a change triggers a relayout (and pill re-fit).
    private var lastWarnShown = false

    @objc private func measureToggleClicked(_ sender: NSButton) {
        AppDelegate.toggleMeasureMode()
    }

    @objc private func snapClicked() {
        OverlayState.shared.snapEnabled.toggle()
    }

    @objc private func edgeRulerClicked() {
        OverlayState.shared.showEdgeRulers.toggle()
    }

    @objc private func zoomInClicked() {
        ToolRegistry.shared.magnifier.adjustZoom(by: 10)
    }

    @objc private func zoomOutClicked() {
        ToolRegistry.shared.magnifier.adjustZoom(by: -10)
    }

    /// The tool whose zoom-control visibility the layout last reflected.
    /// Used to trigger a relayout only when the active tool changes,
    /// rather than on every 15 Hz refresh tick.
    private var lastLaidOutTool: ToolKind?

    @objc private func statusLabelClicked() {
        // Only the Accessibility warning text is clickable. The cursor
        // readout updates 15×/sec, so we re-check the same predicate
        // used in `refresh()` rather than caching a "is warning" flag.
        let state = OverlayState.shared
        if state.isMeasureMode && !MouseCapture.shared.isInstalled {
            PermissionManager.shared.openPrivacySettings(.accessibility)
        }
    }

    deinit {
    }
}

// MARK: - ToolKind color helper (moved from removed MeasurementHandleView)

extension ToolKind {
    var accentColor: Color {
        switch self {
        case .smart:     return .cyan
        case .ruler:     return .blue
        case .rectangle: return .purple
        case .circle:    return .pink
        case .distance:  return .orange
        case .angle:     return .green
        case .magnifier: return .teal
        case .gap:            return .indigo
        case .edgeToEdge:     return .mint
        case .elementToElement: return .brown
        }
    }
}
