import SwiftUI

/// Color tokens. Carbon base, a redline heat ramp for revs and active states, and one cool
/// accent (`ice`) used sparingly for the simulated-drive mode and the low shift lights.
/// Keep `scripts/make_app_icon.py` in sync when changing the heat ramp.
enum Theme {
    // MARK: Carbon surfaces (darkest -> raised)
    static let carbon0 = Color(hex: 0x07080A)   // app background, launch background
    static let carbon1 = Color(hex: 0x0E1014)   // panels
    static let carbon2 = Color(hex: 0x15181D)   // raised controls
    static let carbon3 = Color(hex: 0x1E2128)   // unlit gauge segments, tracks
    static let hairline = Color.white.opacity(0.09)
    static let hairlineStrong = Color.white.opacity(0.16)
    /// Pure white for specular edges, needles and text on the hot accent.
    static let highlight = Color.white

    // MARK: Text (contrast vs carbon0: primary 18:1, secondary 7.6:1, tertiary 3.4:1 — decorative only)
    static let textPrimary = Color(hex: 0xF4F5F7)
    static let textSecondary = Color(hex: 0xA2A8B3)
    static let textTertiary = Color(hex: 0x5E646F)

    // MARK: Heat ramp
    static let graphite = Color(hex: 0x5C616C)
    static let steel = Color(hex: 0xB0B4BC)
    static let ember = Color(hex: 0xFFB23F)
    static let heat = Color(hex: 0xFF6A1A)
    static let redline = Color(hex: 0xFF2438)
    static let redlineDeep = Color(hex: 0xB3121F)

    // MARK: Cool secondary (one only)
    static let ice = Color(hex: 0x5CD6FF)

    /// The signature gradient for active states (ignition, throttle fill).
    static let heatGradient = LinearGradient(
        colors: [ember, heat, redline],
        startPoint: .leading, endPoint: .trailing
    )

    static let ignitionGradient = LinearGradient(
        colors: [Color(hex: 0xFF4A3A), redline, redlineDeep],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    /// Heat ramp color for a position 0...1 along the tach (1 = redline start or above).
    /// `inRedline` forces red. Matches `heat_color` in the icon script.
    static func heat(at t: Double, inRedline: Bool) -> Color {
        if inRedline { return redline }
        let t = min(max(t, 0), 1)
        if t < 0.42 { return graphite.mix(steel, t / 0.42) }
        return ember.mix(heat, (t - 0.42) / 0.58)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// Linear sRGB mix; cheap enough to call per gauge segment.
    func mix(_ other: Color, _ t: Double) -> Color {
        let a = UIColor(self).rgba, b = UIColor(other).rgba
        let t = min(max(t, 0), 1)
        return Color(.sRGB,
                     red: a.r + (b.r - a.r) * t,
                     green: a.g + (b.g - a.g) * t,
                     blue: a.b + (b.b - a.b) * t,
                     opacity: a.a + (b.a - a.a) * t)
    }
}

private extension UIColor {
    var rgba: (r: Double, g: Double, b: Double, a: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
    }
}
