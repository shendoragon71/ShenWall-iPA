import SwiftUI

/// One source for the colour identity of every ShenWall theme. The raw values
/// preserve the choices saved by previous versions of the app.
enum ShenWallPalette: String, CaseIterable, Identifiable {
    case red, crimson = "raspberry", violet = "purple", orange
    var id: String { rawValue }
    var title: String {
        switch self {
        case .red: return "Red Neon"
        case .crimson: return "Crimson"
        case .violet: return "Violet"
        case .orange: return "Orange"
        }
    }
    var hex: UInt {
        switch self {
        case .red: return 0xFF1E27
        case .crimson: return 0xFF0055
        case .violet: return 0x8A2BE2
        case .orange: return 0xFF5500
        }
    }
    var accent: Color {
        Color(red: Double((hex >> 16) & 0xff) / 255,
              green: Double((hex >> 8) & 0xff) / 255,
              blue: Double(hex & 0xff) / 255)
    }
    /// A restrained companion hue for gradients and light, not a second theme.
    var highlight: Color {
        let value: UInt
        switch self {
        case .red: value = 0xFF3B30
        case .crimson: value = 0xFF2A85
        case .violet: value = 0xB026FF
        case .orange: value = 0xFF9500
        }
        return Color(red: Double((value >> 16) & 0xff) / 255,
                     green: Double((value >> 8) & 0xff) / 255,
                     blue: Double(value & 0xff) / 255)
    }
    // The original red graphite gradient, extended to every palette.
    var canvasTint: Color {
        Color(red: Double((hex >> 16) & 0xff) / 255 * 0.12,
              green: Double((hex >> 8) & 0xff) / 255 * 0.186,
              blue: Double(hex & 0xff) / 255 * 0.203)
    }
    var deepAccent: Color {
        switch self {
        case .red: return Color(red: 0.75, green: 0.02, blue: 0.13)
        case .crimson: return Color(red: 0.72, green: 0, blue: 0.27)
        case .violet: return Color(red: 0.37, green: 0, blue: 0.79)
        case .orange: return Color(red: 0.78, green: 0.18, blue: 0)
        }
    }
    var actionText: Color { self == .violet ? .white : Color(red: 0.02, green: 0.02, blue: 0.03) }
    var glow: Color { accent.opacity(0.20) }
    var surfaceTint: Color { accent.opacity(0.10) }
    var border: Color { accent.opacity(0.30) }
    var actionGradient: LinearGradient {
        LinearGradient(colors: [accent, accent.opacity(0.68)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

final class ThemeManager: ObservableObject {
    static let storageKey = "neonAccent"
    private let defaults: UserDefaults
    @Published var selected: ShenWallPalette {
        didSet { defaults.set(selected.rawValue, forKey: Self.storageKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.selected = defaults.string(forKey: Self.storageKey).flatMap(ShenWallPalette.init(rawValue:)) ?? .red
    }
}
