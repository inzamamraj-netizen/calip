import SwiftUI

struct Theme: Equatable, Codable, Hashable, Sendable {
    enum Mode: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
        case dark, light, auto, minimal
        var id: String { rawValue }
        var label: String {
            switch self {
            case .dark: return "Dark"
            case .light: return "Light"
            case .auto: return "Auto"
            case .minimal: return "Minimal"
            }
        }
    }

    var mode: Mode = .dark

    var preferredColorScheme: ColorScheme? {
        switch mode {
        case .dark, .minimal: return .dark
        case .light: return .light
        case .auto: return nil
        }
    }
}
