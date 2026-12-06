import SwiftUI

/// A forward-leaning parallelogram: the house panel shape. `slant` is the horizontal offset
/// between the top and bottom edges.
struct SlantedRectangle: InsettableShape {
    var slant: CGFloat = Geometry.slant
    var cornerRadius: CGFloat = 3
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let s = min(slant, r.width / 3)
        let pts = [
            CGPoint(x: r.minX + s, y: r.minY),
            CGPoint(x: r.maxX, y: r.minY),
            CGPoint(x: r.maxX - s, y: r.maxY),
            CGPoint(x: r.minX, y: r.maxY),
        ]
        var p = Path()
        let c = min(cornerRadius, r.height / 4)
        guard c > 0 else { p.addLines(pts); p.closeSubpath(); return p }
        // Rounded corners via arcs tangent to each pair of edges.
        p.move(to: midpoint(pts[3], pts[0]))
        for i in 0..<4 {
            p.addArc(tangent1End: pts[i], tangent2End: pts[(i + 1) % 4], radius: c)
        }
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> SlantedRectangle {
        var s = self; s.insetAmount += amount; return s
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}

/// Angle helpers for the 270° tach sweep shared by the gauge and the brand mark.
/// Screen angles: 0° = +x, clockwise positive (y down). The sweep starts lower-left.
enum TachGeometry {
    static let startDegrees: Double = 135
    static let sweepDegrees: Double = 270

    static func angle(at fraction: Double) -> Angle {
        .degrees(startDegrees + sweepDegrees * min(max(fraction, 0), 1))
    }

    static func point(center: CGPoint, radius: CGFloat, angle: Angle) -> CGPoint {
        CGPoint(x: center.x + radius * CGFloat(cos(angle.radians)),
                y: center.y + radius * CGFloat(sin(angle.radians)))
    }
}
