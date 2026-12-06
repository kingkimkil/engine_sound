import SwiftUI

/// The single source of truth for the product name. Change the wordmark here and every
/// screen (splash, header, accessibility labels) follows.
enum Brand {
    /// Wordmark, rendered lowercase heavy italic (see `Wordmark`).
    static let wordmark = "enssa"
    /// Secondary line under the wordmark on the splash.
    static let tagline = "ENGINE SOUND"
    /// Korean reading of the name, used for VoiceOver.
    static let spokenName = "엔싸"
}

/// The typeset wordmark: heavy expanded italic, with the three-bar speed streak from the
/// app icon trailing it. Used on the splash (large) and the dashboard header (small).
struct Wordmark: View {
    var size: CGFloat = 44
    var showsStreak: Bool = true

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: size * 0.16) {
            Text(Brand.wordmark)
                .font(.system(size: size, weight: .black).width(.expanded).italic())
                .tracking(-size * 0.02)
                .foregroundStyle(Theme.textPrimary)
            if showsStreak {
                SpeedStreak()
                    .frame(width: size * 0.62, height: size * 0.42)
                    .offset(y: -size * 0.08)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Brand.spokenName)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Three slanted red bars, shortening as they trail off — the motion cue shared by the icon,
/// the wordmark, and the splash.
struct SpeedStreak: View {
    var color: Color = Theme.redline

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height / 4.2
            VStack(alignment: .trailing, spacing: h * 0.6) {
                ForEach(0..<3, id: \.self) { i in
                    SlantedRectangle(slant: h * 0.9)
                        .fill(color.opacity([1.0, 0.66, 0.38][i]))
                        .frame(width: geo.size.width * [1.0, 0.8, 0.6][i], height: h)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityHidden(true)
    }
}
