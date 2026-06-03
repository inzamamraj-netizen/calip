import SwiftUI
import AppKit

@main
struct PMPApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // All visible UI (status bar item, control pill, overlay panels) is
        // owned by the AppDelegate. We expose Settings as a SwiftUI scene so
        // the standard ⌘, keyboard shortcut opens it, but no window is shown
        // on launch — preventing SwiftUI from stealing activation.
        Settings {
            SettingsRootView()
                .frame(minWidth: 520, minHeight: 360)
        }
        .commands { AppCommands() }
    }
}
