import SwiftUI

/// The engine start/stop button: a machined ring with a hot core when running.
struct IgnitionButton: View {
    var isRunning: Bool
    var action: () -> Void

    @ScaledMetric(relativeTo: .headline) private var diameter: CGFloat = Geometry.ignition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let d = min(max(diameter, Geometry.ignition), 132)
        Button(action: action) {
            ZStack {
                // Outer bezel with fine knurl ticks
                Circle()
                    .fill(Theme.carbon2)
                    .overlay(Circle().strokeBorder(Theme.hairlineStrong, lineWidth: 1))
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    let r = size.width / 2
                    for i in 0..<48 {
                        let a = Angle.degrees(Double(i) * 7.5)
                        var p = Path()
                        p.move(to: TachGeometry.point(center: c, radius: r - 3, angle: a))
                        p.addLine(to: TachGeometry.point(center: c, radius: r - 7, angle: a))
                        ctx.stroke(p, with: .color(Theme.highlight.opacity(0.10)), lineWidth: 1)
                    }
                }
                // Status ring
                Circle()
                    .strokeBorder(isRunning ? Theme.redline : Theme.redline.opacity(0.55),
                                  lineWidth: isRunning ? 3 : 2)
                    .padding(9)
                    .glow(Theme.redline, radius: 14, isOn: isRunning)
                // Core
                Circle()
                    .fill(isRunning ? AnyShapeStyle(Theme.ignitionGradient) : AnyShapeStyle(Theme.carbon1))
                    .overlay(Circle().strokeBorder(Theme.highlight.opacity(isRunning ? 0.25 : 0.06), lineWidth: 1))
                    .padding(15)
                VStack(spacing: 2) {
                    Image(systemName: "power")
                        .font(.system(size: d * 0.15, weight: .heavy))
                    Text(isRunning ? "STOP" : "START")
                        .font(.system(size: d * 0.15, weight: .black).width(.expanded).italic())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("ENGINE")
                        .font(.system(size: d * 0.075, weight: .bold).width(.expanded))
                        .tracking(1.2)
                        .opacity(0.75)
                }
                .foregroundStyle(isRunning ? Theme.highlight : Theme.textPrimary)
                .padding(.horizontal, 20)
            }
            .frame(width: d, height: d)
            .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.93))
        .animation(Motion.resolve(Motion.ignition, reduceMotion: reduceMotion), value: isRunning)
        .sensoryFeedback(trigger: isRunning) { _, running in
            running ? Haptics.ignitionOn : Haptics.ignitionOff
        }
        .accessibilityLabel(isRunning ? "엔진 정지" : "엔진 시동")
        .accessibilityValue(isRunning ? "재생 중" : "정지됨")
        .accessibilityHint(isRunning ? "엔진 소리를 멈춥니다" : "엔진 소리를 재생합니다")
    }
}
