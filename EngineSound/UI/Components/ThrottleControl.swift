import SwiftUI

/// A full-width throttle bar. Touch anywhere on the bar and the throttle jumps to your finger,
/// then follows the drag — no small thumb to hunt for. Optional spring back to zero on release
/// makes it behave like a pedal for quick blips.
struct ThrottleControl: View {
    @Binding var value: Double
    var isEnabled: Bool = true
    var returnsToIdle: Bool = false
    /// Hint shown inside the empty bar.
    var restHint: String = "PUSH TO REV"

    @State private var isDragging = false
    @State private var detent = 0
    @ScaledMetric(relativeTo: .body) private var trackHeight: CGFloat = Geometry.throttleHeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Spacing.s) {
            HStack {
                Text("THROTTLE").telemetryLabel()
                Spacer(minLength: Spacing.s)
                Text("\(Int((value * 100).rounded()))%")
                    .font(Typography.value)
                    .foregroundStyle(value > 0.01 ? Theme.textPrimary : Theme.textSecondary)
                    .monospacedDigit()
            }
            .accessibilityHidden(true)

            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                let slant = h * 0.22
                ZStack(alignment: .leading) {
                    SlantedRectangle(slant: slant, cornerRadius: 4)
                        .fill(Theme.carbon1)
                    // Fill: the heat gradient revealed up to the value. The front edge leans with
                    // the track so the fill reads as one slanted blade.
                    let travel = w - slant
                    let x = travel * value
                    Theme.heatGradient
                        .mask {
                            Path { p in
                                p.addLines([CGPoint(x: 0, y: 0), CGPoint(x: x + slant, y: 0),
                                            CGPoint(x: x, y: h), CGPoint(x: 0, y: h)])
                            }
                        }
                        .clipShape(SlantedRectangle(slant: slant, cornerRadius: 4))
                        .opacity(isEnabled ? 1 : 0.35)
                    // Detent marks at 25 / 50 / 75 %
                    ForEach(1..<4, id: \.self) { k in
                        let dx = travel * Double(k) / 4
                        Path { p in
                            p.move(to: CGPoint(x: dx + slant * 0.85, y: h * 0.18))
                            p.addLine(to: CGPoint(x: dx + slant * 0.15, y: h * 0.82))
                        }
                        .stroke(Theme.highlight.opacity(value * 4 >= Double(k) ? 0.4 : 0.12), lineWidth: 1.5)
                    }
                    // Grip: a bright slanted edge riding the fill front
                    let gx = min(max(x, 4), travel - 4)
                    Path { p in
                        p.move(to: CGPoint(x: gx + slant - 1, y: 5))
                        p.addLine(to: CGPoint(x: gx + 1, y: h - 5))
                    }
                    .stroke(Theme.highlight, style: StrokeStyle(lineWidth: isDragging ? 5 : 4, lineCap: .round))
                    .shadow(color: Theme.heat.opacity(isDragging ? 0.9 : 0.6), radius: isDragging ? 10 : 6)
                    .opacity(isEnabled ? (value > 0.005 || isDragging ? 1 : 0.55) : 0.4)
                    // Speed-line hint at rest
                    if value < 0.02 {
                        HStack(spacing: Spacing.s) {
                            Text(restHint)
                                .font(Typography.caption).tracking(2)
                            Image(systemName: "chevron.right.2")
                                .font(.system(.footnote, weight: .heavy))
                        }
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .allowsHitTesting(false)
                    }
                }
                .overlay(SlantedRectangle(slant: slant, cornerRadius: 4)
                    .strokeBorder(isDragging ? Theme.heat.opacity(0.6) : Theme.hairlineStrong, lineWidth: 1))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            guard isEnabled else { return }
                            isDragging = true
                            set((g.location.x - slant / 2) / (w - slant))
                        }
                        .onEnded { _ in
                            isDragging = false
                            if returnsToIdle {
                                withAnimation(Motion.resolve(Motion.release, reduceMotion: reduceMotion)) { value = 0 }
                                detent = 0
                            }
                        }
                )
            }
            .frame(height: min(max(trackHeight, Geometry.throttleHeight), 104))
        }
        .sensoryFeedback(Haptics.detent, trigger: detent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("스로틀")
        .accessibilityValue("\(Int((value * 100).rounded()))퍼센트")
        .accessibilityHint("위나 아래로 쓸어 스로틀을 조절합니다")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(value + 0.1)
            case .decrement: set(value - 0.1)
            @unknown default: break
            }
        }
    }

    private func set(_ v: Double) {
        let clamped = min(max(v, 0), 1)
        value = clamped
        let d = Int((clamped * 4).rounded(.down))
        if d != detent { detent = d }
    }
}
