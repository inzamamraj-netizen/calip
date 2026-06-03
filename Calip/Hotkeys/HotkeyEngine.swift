import AppKit
import Carbon
import os.log
import Observation

/// Global and local hotkey engine. Local hotkeys work without Input
/// Monitoring permission; global hotkeys need the user to grant that
/// permission in System Settings → Privacy & Security.
@MainActor
@Observable
final class HotkeyEngine {
    static let shared = HotkeyEngine()

    enum Scope: Sendable { case local, global }

    struct Binding: Hashable, Sendable {
        let scope: Scope
        let keyCode: UInt16
        let modifiers: NSEvent.ModifierFlags

        // ⌃⌥⌘␣ — toggle screen-wide measure mode (MouseCapture).
        // ⌃⌥⌘T is overlay, ⌃⌥⌘P is pill, ⌃⌥⌘M is magnifier — Space is the
        // remaining natural "do it" modifier on the right hand.
        static let toggleMeasureMode      = Binding(scope: .global, keyCode: 49, modifiers: [.command, .option, .control]) // kVK_Space = 49
        // ⌃⌥⌘R — activate ruler (R = ruler, the canonical tool).
        static let rulerHotkey           = Binding(scope: .global, keyCode: 15, modifiers: [.command, .option, .control]) // kVK_ANSI_R = 15
        // ⌃⌥⌘P — show / hide the control pill (the only clickable element).
        static let togglePill            = Binding(scope: .global, keyCode: 14, modifiers: [.command, .option, .control]) // kVK_ANSI_P = 14
        // ⌃⌥⌘T — show / hide the overlay panel (measurement graphics).
        static let toggleOverlay         = Binding(scope: .global, keyCode: 17, modifiers: [.command, .option, .control]) // kVK_ANSI_T = 17
        static let ruler                 = Binding(scope: .global, keyCode: 18, modifiers: [.command, .option, .control]) // ⌃⌥⌘1
        static let rectangle             = Binding(scope: .global, keyCode: 19, modifiers: [.command, .option, .control]) // ⌃⌥⌘2
        static let circle                = Binding(scope: .global, keyCode: 20, modifiers: [.command, .option, .control]) // ⌃⌥⌘3
        static let distance              = Binding(scope: .global, keyCode: 21, modifiers: [.command, .option, .control]) // ⌃⌥⌘4
        static let angle                 = Binding(scope: .global, keyCode: 23, modifiers: [.command, .option, .control]) // ⌃⌥⌘5
        static let magnifier             = Binding(scope: .global, keyCode: 46, modifiers: [.command, .option, .control]) // ⌃⌥⌘M
        // ⌃⌥⌘K — toggle the floating command palette. Mirrors ⌘K in
        // editors / Raycast. K is unused in the toolset (R is ruler,
        // P is pill, T is overlay, M is magnifier).
        static let toggleCommandPalette  = Binding(scope: .global, keyCode: 40, modifiers: [.command, .option, .control]) // kVK_ANSI_K = 40
        // Smart-measurement tools. G = gap, E = edge, L = link (line
        // between elements). kVK_ANSI_G = 5, kVK_ANSI_E = 14, kVK_ANSI_L = 37.
        static let gap                  = Binding(scope: .global, keyCode: 5,  modifiers: [.command, .option, .control]) // ⌃⌥⌘G
        static let edgeToEdge           = Binding(scope: .global, keyCode: 14, modifiers: [.command, .option, .control]) // ⌃⌥⌘E
        static let elementToElement     = Binding(scope: .global, keyCode: 37, modifiers: [.command, .option, .control]) // ⌃⌥⌘L
        // ⇧⌃⌥⌘/ — show the permission onboarding window. kVK_ANSI_Slash
        // is the physical key, Shift produces "?" on US layouts.
        static let showOnboarding        = Binding(scope: .global, keyCode: 44, modifiers: [.command, .option, .control, .shift]) // ⇧⌃⌥⌘?
        // ⇧⌃⌥⌘C — copy the always-on color swatch's current hex to the
        // clipboard. C alone is owned by the magnifier's in-tool
        // copy. Shift makes it unambiguous globally.
        static let copyColorHex          = Binding(scope: .global, keyCode: 8,  modifiers: [.command, .option, .control, .shift]) // kVK_ANSI_C = 8

        static func == (lhs: Binding, rhs: Binding) -> Bool {
            lhs.scope == rhs.scope && lhs.keyCode == rhs.keyCode && lhs.modifiers.rawValue == rhs.modifiers.rawValue
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(scope)
            hasher.combine(keyCode)
            hasher.combine(modifiers.rawValue)
        }
    }

    struct Action: Sendable {
        let name: String
        let perform: @MainActor @Sendable () -> Void
    }

    private let logger = Logger(subsystem: "com.calip.app", category: "Hotkeys")
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var bindings: [Binding: Action] = [:]

    private init() {
        registerDefaults()
        installMonitors()
    }

    private func registerDefaults() {
        bindings[.toggleMeasureMode] = Action(name: "Toggle Measure Mode") {
            AppDelegate.toggleMeasureMode()
        }
        bindings[.rulerHotkey] = Action(name: "Activate Ruler") {
            ToolRegistry.shared.activate(.ruler)
            NotificationCenter.default.post(name: .pmpShowPill, object: nil)
        }
        bindings[.togglePill] = Action(name: "Toggle Pill") {
            NotificationCenter.default.post(name: .pmpTogglePill, object: nil)
        }
        bindings[.toggleOverlay] = Action(name: "Toggle Overlay") {
            NotificationCenter.default.post(name: .pmpToggleOverlay, object: nil)
        }
        bindings[.ruler]     = Action(name: "Ruler")     { ToolRegistry.shared.activate(.ruler) }
        bindings[.rectangle] = Action(name: "Rectangle") { ToolRegistry.shared.activate(.rectangle) }
        bindings[.circle]    = Action(name: "Circle")    { ToolRegistry.shared.activate(.circle) }
        bindings[.angle]     = Action(name: "Angle")     { ToolRegistry.shared.activate(.angle) }
        bindings[.magnifier] = Action(name: "Magnifier") { ToolRegistry.shared.activate(.magnifier) }
        bindings[.gap]              = Action(name: "Gap")              { ToolRegistry.shared.activate(.gap) }
        bindings[.edgeToEdge]       = Action(name: "Edge to Edge")     { ToolRegistry.shared.activate(.edgeToEdge) }
        bindings[.elementToElement] = Action(name: "Element to Element") { ToolRegistry.shared.activate(.elementToElement) }
        bindings[.toggleCommandPalette] = Action(name: "Toggle Command Palette") {
            CommandPaletteWindow.shared.toggle()
        }
        bindings[.showOnboarding] = Action(name: "Show Onboarding") {
            OnboardingWindow.shared.present()
        }
        bindings[.copyColorHex] = Action(name: "Copy Color Hex") {
            guard let hex = ControlPillWindow.lastSampledHex else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(hex, forType: .string)
        }
    }

    func rebind(_ binding: Binding, action: @MainActor @Sendable @escaping () -> Void) {
        bindings[binding] = Action(name: "Custom", perform: action)
    }

    private func installMonitors() {
        // Local monitor: catches events when our app is frontmost.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            let binding = Binding(scope: .local, keyCode: event.keyCode, modifiers: event.modifierFlags.intersection(.deviceIndependentFlagsMask))
            if let action = self.bindings[binding] {
                Task { @MainActor in action.perform() }
                return nil
            }
            return event
        }
        // Global monitor: requires Input Monitoring permission.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return }
            let binding = Binding(scope: .global, keyCode: event.keyCode, modifiers: event.modifierFlags.intersection(.deviceIndependentFlagsMask))
            if let action = self.bindings[binding] {
                Task { @MainActor in action.perform() }
            }
        }
    }

    func shutdown() {
        if let m = localMonitor  { NSEvent.removeMonitor(m); localMonitor = nil }
        if let m = globalMonitor { NSEvent.removeMonitor(m); globalMonitor = nil }
    }
}

extension Notification.Name {
    static let pmpToggleOverlay = Notification.Name("pmp.toggleOverlay")
    static let pmpTogglePill = Notification.Name("pmp.togglePill")
    static let pmpShowPill = Notification.Name("pmp.showPill")
    /// Posted by the setup guide's primary button to dismiss onboarding and
    /// bring up the measuring overlay + control pill.
    static let calipFinishOnboarding = Notification.Name("calip.finishOnboarding")
}
