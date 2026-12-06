import SwiftUI

/// Type tokens. System fonts only: SF Pro in its expanded / condensed widths, heavy italics
/// for motorsport display, monospaced digits for anything live.
enum Typography {
    /// Small all-caps telemetry label (RPM, KM/H, GEAR). Scales with Dynamic Type.
    static let label = Font.system(.caption2, weight: .bold).width(.expanded)
    static let labelTracking: CGFloat = 1.6

    /// Slightly larger label for control captions.
    static let caption = Font.system(.footnote, weight: .bold).width(.expanded)

    /// Value line inside panels (e.g. "8 CYL"). Scales.
    static let value = Font.system(.subheadline, weight: .semibold).width(.expanded).monospacedDigit()

    /// Panel title (engine name). Scales.
    static let title = Font.system(.title, weight: .black).width(.expanded).italic()

    /// Button text (START / STOP). Scales.
    static let button = Font.system(.headline, weight: .black).width(.expanded).italic()

    /// Korean body copy (notices).
    static let body = Font.system(.body)
    static let bodyEmphasis = Font.system(.body, weight: .semibold)
    static let headline = Font.system(.title2, weight: .bold)

    /// Fixed-size display numerals for live readouts. Sizes come from `@ScaledMetric` or the
    /// gauge diameter so they can be capped.
    static func numeral(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy).width(.condensed).italic().monospacedDigit()
    }

    /// Gear digit: the boldest thing on screen.
    static func gear(_ size: CGFloat) -> Font {
        .system(size: size, weight: .black).width(.expanded).italic().monospacedDigit()
    }
}

extension View {
    /// Applies the tracked all-caps telemetry label style.
    func telemetryLabel(_ color: Color = Theme.textSecondary) -> some View {
        self.font(Typography.label)
            .tracking(Typography.labelTracking)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}
