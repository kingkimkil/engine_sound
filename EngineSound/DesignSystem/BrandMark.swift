import SwiftUI

/// The tach symbol from the app icon, drawn live so the splash can animate it.
///
/// Geometry mirrors `draw_mark` in `scripts/make_app_icon.py`. At `lit == 0, needle == 0`
/// it matches the static `LaunchLogo` image pixel-for-pixel in layout, which is what makes
/// the system launch screen hand off seamlessly to `SplashView`.
struct BrandMark: View {
    /// Fraction of segments lit, 0...1.
    var lit: Double = 1
    /// Needle position along the sweep, 0...1.
    var needle: Double = 0.86
    /// Draw a glow behind lit redline segments.
    var glow: Bool = true

    nonisolated static let segments = 9
    nonisolated static let gapDegrees: Double = 4
    nonisolated static let redlineFrom: Double = 7.0 / 9.0
    nonisolated static let track = Color(hex: 0x262930)

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: (size.height - s) / 2 + s * 0.515)
            let rOut = s * 0.385, stroke = s * 0.125, rIn = rOut - stroke
            let per = (TachGeometry.sweepDegrees - Self.gapDegrees * Double(Self.segments - 1)) / Double(Self.segments)

            func segment(_ i: Int, skew: Double, grow: CGFloat = 0) -> Path {
                let a0 = TachGeometry.startDegrees + Double(i) * (per + Self.gapDegrees)
                let a1 = a0 + per
                var p = Path()
                p.addArc(center: c, radius: rOut + grow, startAngle: .degrees(a0 + skew),
                         endAngle: .degrees(a1 + skew), clockwise: false)
                p.addArc(center: c, radius: rIn - grow, startAngle: .degrees(a1),
                         endAngle: .degrees(a0), clockwise: true)
                p.closeSubpath()
                return p
            }

            for i in 0..<Self.segments {
                let t = (Double(i) + 0.5) / Double(Self.segments)
                let isLit = t <= lit
                let color: Color = isLit ? Self.color(at: t) : Self.track
                if isLit && glow && t >= Self.redlineFrom - 0.12 {
                    ctx.fill(segment(i, skew: 2.2, grow: stroke * 0.22), with: .color(color.opacity(0.22)))
                    ctx.fill(segment(i, skew: 2.2, grow: stroke * 0.10), with: .color(color.opacity(0.30)))
                }
                ctx.fill(segment(i, skew: 2.2), with: .color(color))
            }

            // Needle blade
            let a = TachGeometry.angle(at: needle)
            let dir = CGPoint(x: cos(a.radians), y: sin(a.radians))
            let perp = CGPoint(x: -dir.y, y: dir.x)
            let tipR = rIn + stroke * 0.35, tailR = s * 0.07, halfW = s * 0.032
            var blade = Path()
            blade.move(to: CGPoint(x: c.x + dir.x * tipR, y: c.y + dir.y * tipR))
            blade.addLine(to: CGPoint(x: c.x + perp.x * halfW, y: c.y + perp.y * halfW))
            blade.addLine(to: CGPoint(x: c.x - dir.x * tailR, y: c.y - dir.y * tailR))
            blade.addLine(to: CGPoint(x: c.x - perp.x * halfW, y: c.y - perp.y * halfW))
            blade.closeSubpath()
            ctx.fill(blade, with: .color(Theme.textPrimary))

            // Hub
            let hub = s * 0.062, inner = hub * 0.55
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - hub, y: c.y - hub, width: hub * 2, height: hub * 2)),
                     with: .color(Theme.redline))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - inner, y: c.y - inner, width: inner * 2, height: inner * 2)),
                     with: .color(Theme.carbon0))
        }
        .accessibilityHidden(true)
    }

    /// Same ramp as `heat_color` in the icon script.
    nonisolated static func color(at t: Double) -> Color {
        if t < 0.34 { return Color(hex: 0x5C616C).mix(Color(hex: 0xB0B4BC), t / 0.34) }
        if t < redlineFrom { return Theme.ember.mix(Theme.heat, (t - 0.34) / (redlineFrom - 0.34)) }
        return Theme.redline
    }
}
