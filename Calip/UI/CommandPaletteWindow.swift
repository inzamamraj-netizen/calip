import SwiftUI
import AppKit
import os.log

// MARK: - Action model

struct PaletteAction: Identifiable {
    let id: String          // stable id (so SwiftUI doesn't re-create rows on filter)
    let title: String
    let symbol: String
    let keys: String
    let perform: @MainActor @Sendable () -> Void
}

// MARK: - SwiftUI body

struct CommandPaletteView: View {
    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    let actions: [PaletteAction]
    let onCommit: (PaletteAction) -> Void
    let onCancel: () -> Void

    @FocusState private var focused: Bool

    private var filtered: [PaletteAction] {
        guard !query.isEmpty else { return actions }
        return actions.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Type a command…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { commitSelected() }
            }
            .padding(16)

            Divider()

            if filtered.isEmpty {
                VStack {
                    Spacer()
                    Text("No matches")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                    Spacer()
                }
                .frame(minHeight: 160)
            } else {
                List(Array(filtered.enumerated()), id: \.element.id) { index, action in
                    HStack {
                        Image(systemName: action.symbol)
                            .frame(width: 22)
                        Text(action.title)
                        Spacer()
                        if !action.keys.isEmpty {
                            Text(action.keys)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .listRowBackground(index == selectedIndex ? Color.accentColor.opacity(0.18) : Color.clear)
                    .onTapGesture {
                        selectedIndex = index
                        commitSelected()
                    }
                }
                .listStyle(.plain)
                .frame(minHeight: 200, maxHeight: 320)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { focused = true }
        .onChange(of: query) { _, _ in
            // Clamp selected index so it stays inside the filtered list.
            if selectedIndex >= filtered.count { selectedIndex = max(0, filtered.count - 1) }
        }
        .onKeyPress(.upArrow) {
            moveSelection(by: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveSelection(by: 1)
            return .handled
        }
        .onKeyPress(.escape) {
            onCancel()
            return .handled
        }
    }

    private func commitSelected() {
        guard !filtered.isEmpty else { return }
        let i = max(0, min(selectedIndex, filtered.count - 1))
        onCommit(filtered[i])
    }

    private func moveSelection(by delta: Int) {
        guard !filtered.isEmpty else { return }
        let n = filtered.count
        selectedIndex = (selectedIndex + delta + n) % n
    }
}

// MARK: - NSPanel

/// Floating, always-on-top command palette window. Singleton so the
/// hotkey (and menu item) toggle the same instance and the user's
/// in-progress query / selection survive a close + reopen.
@MainActor
final class CommandPaletteWindow: NSPanel {
    static let shared = CommandPaletteWindow()

    private let logger = Logger(subsystem: "com.calip.app", category: "Palette")
    private let content: NSHostingView<CommandPaletteView>

    private init() {
        let actions = CommandPaletteWindow.makeActions()
        self.content = NSHostingView(
            rootView: CommandPaletteView(
                actions: actions,
                onCommit: { action in
                    Task { @MainActor in
                        action.perform()
                        CommandPaletteWindow.shared.orderOut(nil)
                    }
                },
                onCancel: {
                    CommandPaletteWindow.shared.orderOut(nil)
                }
            )
        )
        let frame = NSRect(x: 0, y: 0, width: 520, height: 360)
        super.init(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .screenSaver
        self.isMovableByWindowBackground = true
        self.title = "Command Palette"
        self.titlebarAppearsTransparent = true
        self.titleVisibility = .hidden
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.becomesKeyOnlyIfNeeded = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.minSize = NSSize(width: 420, height: 240)
        self.allowsToolTipsWhenApplicationIsInactive = true
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.contentView = content
        self.content.frame = NSRect(origin: .zero, size: frame.size)
        self.content.autoresizingMask = [.width, .height]
        logger.info("Command palette installed")
    }

    /// Show the palette if hidden, hide it if visible. Re-centers on the
    /// screen the cursor is currently on (mirrors Spotlight / Raycast UX).
    func toggle() {
        if isVisible {
            orderOut(nil)
            return
        }
        centerOnCursorScreen()
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        logger.info("Palette shown")
    }

    private func centerOnCursorScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen else { return }
        let vf = screen.visibleFrame
        let size = frame.size
        let origin = NSPoint(
            x: vf.midX - size.width / 2,
            y: vf.midY - size.height / 2 + 120
        )
        setFrameOrigin(origin)
    }

    private static func makeActions() -> [PaletteAction] {
        [
            PaletteAction(id: "toggleOverlay", title: "Toggle Overlay", symbol: "eye", keys: "⌃⌥⌘T") {
                NotificationCenter.default.post(name: .pmpToggleOverlay, object: nil)
            },
            PaletteAction(id: "togglePill", title: "Toggle Pill", symbol: "rectangle.topthird.inset.filled", keys: "⌃⌥⌘P") {
                NotificationCenter.default.post(name: .pmpTogglePill, object: nil)
            },
            PaletteAction(id: "toolRuler", title: "Ruler Tool", symbol: "ruler", keys: "⌃⌥⌘1") {
                ToolRegistry.shared.activate(.ruler)
            },
            PaletteAction(id: "toolRectangle", title: "Rectangle Tool", symbol: "rectangle", keys: "⌃⌥⌘2") {
                ToolRegistry.shared.activate(.rectangle)
            },
            PaletteAction(id: "toolCircle", title: "Circle Tool", symbol: "circle", keys: "⌃⌥⌘3") {
                ToolRegistry.shared.activate(.circle)
            },
            PaletteAction(id: "toolDistance", title: "Distance Tool", symbol: "arrow.left.and.right", keys: "⌃⌥⌘4") {
                ToolRegistry.shared.activate(.distance)
            },
            PaletteAction(id: "toolAngle", title: "Angle Tool", symbol: "angle", keys: "⌃⌥⌘5") {
                ToolRegistry.shared.activate(.angle)
            },
            PaletteAction(id: "toolMagnifier", title: "Magnifier Tool", symbol: "magnifyingglass", keys: "⌃⌥⌘M") {
                ToolRegistry.shared.activate(.magnifier)
            },
            PaletteAction(id: "toolGap", title: "Gap Tool (auto-detect spacing)", symbol: "arrow.up.and.down.text.horizontal", keys: "⌃⌥⌘G") {
                ToolRegistry.shared.activate(.gap)
            },
            PaletteAction(id: "toolEdgeToEdge", title: "Edge to Edge (snap caliper)", symbol: "ruler.fill", keys: "⌃⌥⌘E") {
                ToolRegistry.shared.activate(.edgeToEdge)
            },
            PaletteAction(id: "toolElementToElement", title: "Element to Element", symbol: "arrow.left.and.right.text.vertical", keys: "⌃⌥⌘L") {
                ToolRegistry.shared.activate(.elementToElement)
            },
            PaletteAction(id: "openSettings", title: "Open Settings…", symbol: "gear", keys: "⌘,") {
                AppDelegate.openSettings()
            },
            PaletteAction(id: "showOnboarding", title: "Show Onboarding…", symbol: "lock.shield", keys: "⌃⌥⌘/") {
                OnboardingWindow.shared.present()
            },
            PaletteAction(id: "toggleEdgeRulers", title: "Toggle Edge Rulers", symbol: "ruler", keys: "") {
                OverlayState.shared.showEdgeRulers.toggle()
            },
            PaletteAction(id: "exportPNG", title: "Export Last Measurement as PNG", symbol: "square.and.arrow.up", keys: "") {
                guard let last = HistoryStore.shared.items.last else { return }
                _ = try? Exporter.export(.png, measurements: [last], panel: OverlayCoordinator.shared.panels.first)
            },
            PaletteAction(id: "exportJSON", title: "Export Last Measurement as JSON", symbol: "curlybraces", keys: "") {
                guard let last = HistoryStore.shared.items.last else { return }
                _ = try? Exporter.export(.json, measurements: [last])
            },
            PaletteAction(id: "copyColor", title: "Copy Color Hex", symbol: "eyedropper", keys: "⇧⌃⌥⌘C") {
                guard let hex = ControlPillWindow.lastSampledHex else { return }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(hex, forType: .string)
            }
        ]
    }
}
