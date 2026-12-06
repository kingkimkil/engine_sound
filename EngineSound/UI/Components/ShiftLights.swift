import SwiftUI

/// A strip of slanted shift lights above the tach, motorsport-wheel style but in our own
/// palette: ice -> ember -> redline. At the limiter every light blinks red (solid under
/// Reduce Motion).
struct ShiftLights: View {
    var rpm: Double
    var redlineRPM: Double
    var count: Int = 12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Lights start coming on at this fraction of the redline.
    static let startFraction = 0.62

    var body: some View {
        let atLimiter = rpm >= redlineRPM - 1
        Group {
            if atLimiter && !reduceMotion {
                TimelineView(.periodic(from: .now, by: 1 / (Motion.limiterBlinkHz * 2))) { ctx in
                    let on = Int(ctx.date.timeIntervalSinceReferenceDate * Motion.limiterBlinkHz * 2) % 2 == 0
                    lights(lit: count, limiter: true, blinkOn: on)
                }
            } else {
                let start = redlineRPM * Self.startFraction
                let f = (rpm - start) / (redlineRPM - start)
                lights(lit: atLimiter ? count : Int((min(max(f, 0), 1) * Double(count)).rounded(.down)),
                       limiter: atLimiter, blinkOn: true)
            }
        }
        .accessibilityHidden(true)  // the tach carries the spoken value
    }

    private func lights(lit: Int, limiter: Bool, blinkOn: Bool) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { i in
                let isOn = i < lit && blinkOn
                let color = limiter ? Theme.redline : color(for: i)
                SlantedRectangle(slant: 4, cornerRadius: 1.5)
                    .fill(isOn ? color : Theme.carbon3)
                    .overlay(SlantedRectangle(slant: 4, cornerRadius: 1.5)
                        .strokeBorder(isOn ? Theme.highlight.opacity(0.25) : Theme.hairline, lineWidth: 0.5))
                    .shadow(color: color.opacity(isOn ? 0.7 : 0), radius: 5)
            }
        }
        .frame(height: 9)
    }

    private func color(for i: Int) -> Color {
        let f = Double(i) / Double(count)
        if f < 0.34 { return Theme.ice }
        if f < 0.67 { return Theme.ember }
        return Theme.redline
    }
}
