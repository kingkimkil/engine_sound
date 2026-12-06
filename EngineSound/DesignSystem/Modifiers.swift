import SwiftUI

extension View {
    /// Slanted carbon panel with a hairline edge.
    func slantedPanel(fill: Color = Theme.carbon1, stroke: Color = Theme.hairline,
                      slant: CGFloat = Geometry.slant) -> some View {
        background {
            SlantedRectangle(slant: slant)
                .fill(fill)
                .overlay(SlantedRectangle(slant: slant).strokeBorder(stroke, lineWidth: 1))
        }
    }

    /// Two stacked shadows read as a light bloom. Use on static or rarely-changing elements
    /// only — the gauge draws its own cheap glow instead.
    func glow(_ color: Color, radius: CGFloat = 12, isOn: Bool = true) -> some View {
        self
            .shadow(color: color.opacity(isOn ? 0.55 : 0), radius: radius * 0.35)
            .shadow(color: color.opacity(isOn ? 0.35 : 0), radius: radius)
    }
}

/// Carbon background: near-black with a faint radial lift behind the gauge and diagonal
/// hairlines. Rendered once (drawingGroup), never animates.
struct CarbonBackground: View {
    var body: some View {
        ZStack {
            Theme.carbon0
            RadialGradient(colors: [Color(hex: 0x1A1D23), Theme.carbon0],
                           center: UnitPoint(x: 0.5, y: 0.42), startRadius: 10, endRadius: 520)
            Canvas { ctx, size in
                var p = Path()
                let step: CGFloat = 7
                var x: CGFloat = -size.height
                while x < size.width {
                    p.move(to: CGPoint(x: x, y: size.height))
                    p.addLine(to: CGPoint(x: x + size.height * 0.36, y: 0))
                    x += step
                }
                ctx.stroke(p, with: .color(.white.opacity(0.018)), lineWidth: 1)
            }
        }
        .drawingGroup()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Press feedback for custom buttons: a quick squash, reduced to opacity under Reduce Motion.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.95
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.8 : 1)
            .animation(Motion.snappy, value: configuration.isPressed)
    }
}
