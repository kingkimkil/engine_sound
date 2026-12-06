import SwiftUI

/// The 270° segmented tachometer. Built in two Canvas layers:
/// - `TachDial` (ticks, numerals, red zone, unlit LED track) only depends on the scale, so it
///   is Equatable and skipped when only `rpm` changes.
/// - `TachLiveArc` (lit segments, glow, sweep pointer) is the only part redrawn per frame:
///   ~40 stroked arcs, no blur, no offscreen effects.
/// The gear and live RPM digits sit in the middle.
struct TachometerGauge: View {
    var rpm: Double
    var idleRPM: Double
    var redlineRPM: Double
    var maxRPM: Double
    var gear: Int
    var isActive: Bool

    /// Height / width of the gauge's frame. The arc's open bottom lets the frame be shorter
    /// than it is wide.
    nonisolated static let aspect: CGFloat = 0.9

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height / Self.aspect)
            let r = w / 2
            ZStack {
                TachDial(redlineRPM: redlineRPM, maxRPM: maxRPM)
                    .equatable()
                TachLiveArc(rpm: rpm, redlineRPM: redlineRPM, maxRPM: maxRPM, isActive: isActive)
                    .accessibilityElement()
                    .accessibilityLabel("엔진 회전수")
                    .accessibilityValue(spokenRPM)
                    .accessibilityAddTraits(.updatesFrequently)

                GearIndicator(gear: gear, size: r * 0.62, isHot: rpm >= redlineRPM - 1)
                    .position(x: r, y: r * 0.98)
                // Live digits sit in the open mouth of the dial, like a cluster readout.
                RPMDigits(rpm: rpm, size: r * 0.2, isActive: isActive, isHot: rpm >= redlineRPM - 1)
                    .accessibilityHidden(true)
                    .position(x: r, y: r * 1.64)
            }
            .frame(width: w, height: w * Self.aspect)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .aspectRatio(1 / Self.aspect, contentMode: .fit)
    }

    private var spokenRPM: String {
        let value = Int((rpm / 10).rounded() * 10)
        return rpm >= redlineRPM - 1 ? "\(value) RPM, 레드라인" : "\(value) RPM"
    }
}

// MARK: - Shared geometry

private struct TachLayout {
    let center: CGPoint
    let r: CGFloat
    var ledRadius: CGFloat { r * 0.80 }
    var ledWidth: CGFloat { r * 0.115 }
    var tickOuter: CGFloat { r * 0.975 }
    var numeralRadius: CGFloat { r * 0.585 }

    init(size: CGSize) {
        let w = min(size.width, size.height / TachometerGauge.aspect)
        r = w / 2
        center = CGPoint(x: size.width / 2, y: r)
    }

    static let segmentRPM: Double = 250
    static let segmentGapDegrees: Double = 1.6

    func angle(_ rpm: Double, max: Double) -> Angle { TachGeometry.angle(at: rpm / max) }
}

// MARK: - Static dial

private struct TachDial: View, Equatable {
    var redlineRPM: Double
    var maxRPM: Double

    var body: some View {
        Canvas { ctx, size in
            let L = TachLayout(size: size)
            let c = L.center

            // Unlit LED segments
            let count = Int((maxRPM / TachLayout.segmentRPM).rounded())
            for i in 0..<count {
                let lo = Double(i) * TachLayout.segmentRPM, hi = lo + TachLayout.segmentRPM
                var p = Path()
                p.addArc(center: c, radius: L.ledRadius,
                         startAngle: L.angle(lo, max: maxRPM) + .degrees(TachLayout.segmentGapDegrees / 2),
                         endAngle: L.angle(hi, max: maxRPM) - .degrees(TachLayout.segmentGapDegrees / 2),
                         clockwise: false)
                let inRed = lo >= redlineRPM
                ctx.stroke(p, with: .color(inRed ? Theme.redlineDeep.opacity(0.35) : Theme.carbon3),
                           style: StrokeStyle(lineWidth: L.ledWidth, lineCap: .butt))
            }

            // Red zone band on the outer rim (hatched for a "do not hold here" read)
            var band = Path()
            band.addArc(center: c, radius: L.tickOuter, startAngle: L.angle(redlineRPM, max: maxRPM),
                        endAngle: L.angle(maxRPM, max: maxRPM), clockwise: false)
            ctx.stroke(band, with: .color(Theme.redline), style: StrokeStyle(lineWidth: L.r * 0.03, lineCap: .butt))

            // Ticks: majors every 1000, minors every 250
            let steps = Int(maxRPM / 250)
            for i in 0...steps {
                let v = Double(i) * 250
                let isMajor = i % 4 == 0, isHalf = i % 2 == 0
                let a = L.angle(v, max: maxRPM)
                let len = L.r * (isMajor ? 0.085 : isHalf ? 0.05 : 0.03)
                let inner = L.tickOuter - L.r * 0.035 - len
                let outer = L.tickOuter - L.r * 0.035
                var t = Path()
                t.move(to: TachGeometry.point(center: c, radius: inner, angle: a))
                t.addLine(to: TachGeometry.point(center: c, radius: outer, angle: a))
                let color: Color = v >= redlineRPM ? Theme.redline
                    : isMajor ? Theme.textPrimary.opacity(0.85) : Theme.textTertiary
                ctx.stroke(t, with: .color(color), lineWidth: isMajor ? 2.5 : 1.2)
            }

            // Numerals (x1000)
            let majors = Int(maxRPM / 1000)
            for k in 0...majors {
                let v = Double(k) * 1000
                let a = L.angle(v, max: maxRPM)
                let pt = TachGeometry.point(center: c, radius: L.numeralRadius, angle: a)
                let text = Text("\(k)")
                    .font(Typography.numeral(L.r * 0.115))
                    .foregroundStyle(v >= redlineRPM ? Theme.redline : Theme.textSecondary)
                ctx.draw(text, at: pt, anchor: .center)
            }

        }
        .accessibilityHidden(true)
    }
}

// MARK: - Live arc

private struct TachLiveArc: View {
    var rpm: Double
    var redlineRPM: Double
    var maxRPM: Double
    var isActive: Bool

    var body: some View {
        Canvas { ctx, size in
            let L = TachLayout(size: size)
            let c = L.center
            let value = min(max(rpm, 0), maxRPM)
            let hot = value >= redlineRPM - 1
            let dim = isActive ? 1.0 : 0.55

            // Glow: the lit arc tail as one path, stroked wide and faint (two passes, no blur).
            if value > 0 {
                var arc = Path()
                // Only the leading ~1800 rpm glows: a hot tail, not a muddy halo over the whole arc.
                let tailStart = hot ? 0 : max(0, value - 1800)
                arc.addArc(center: c, radius: L.ledRadius, startAngle: L.angle(tailStart, max: maxRPM),
                           endAngle: L.angle(value, max: maxRPM), clockwise: false)
                let glowColor = hot ? Theme.redline : Theme.heat(at: value / redlineRPM, inRedline: false)
                let strength = isActive ? (0.10 + 0.22 * (value / maxRPM)) : 0.0
                ctx.stroke(arc, with: .color(glowColor.opacity(strength * 0.6)),
                           style: StrokeStyle(lineWidth: L.ledWidth * 2.2, lineCap: .butt))
                ctx.stroke(arc, with: .color(glowColor.opacity(strength)),
                           style: StrokeStyle(lineWidth: L.ledWidth * 1.45, lineCap: .butt))
            }

            // Lit LED segments (the top one fills partially, so motion is continuous)
            let count = Int((maxRPM / TachLayout.segmentRPM).rounded())
            let half = TachLayout.segmentGapDegrees / 2
            for i in 0..<count {
                let lo = Double(i) * TachLayout.segmentRPM
                if lo >= value { break }
                let hi = min(lo + TachLayout.segmentRPM, value)
                let a0 = L.angle(lo, max: maxRPM) + .degrees(half)
                let a1 = max(a0, L.angle(hi, max: maxRPM) - .degrees(hi < lo + TachLayout.segmentRPM ? 0 : half))
                var p = Path()
                p.addArc(center: c, radius: L.ledRadius, startAngle: a0, endAngle: a1, clockwise: false)
                let color = hot ? Theme.redline
                    : Theme.heat(at: (lo + 125) / redlineRPM, inRedline: lo >= redlineRPM)
                ctx.stroke(p, with: .color(color.opacity(dim)),
                           style: StrokeStyle(lineWidth: L.ledWidth, lineCap: .butt))
            }

            // Sweep pointer: a short white blade riding over the LED ring
            let a = L.angle(value, max: maxRPM)
            let inner = L.ledRadius - L.ledWidth * 0.85
            let outer = L.tickOuter + L.r * 0.01
            var needle = Path()
            needle.move(to: TachGeometry.point(center: c, radius: inner, angle: a))
            needle.addLine(to: TachGeometry.point(center: c, radius: outer, angle: a))
            let needleColor = hot ? Theme.redline : Theme.textPrimary
            ctx.stroke(needle, with: .color(needleColor.opacity(0.25 * dim)),
                       style: StrokeStyle(lineWidth: 9, lineCap: .round))
            ctx.stroke(needle, with: .color(needleColor.opacity(dim)),
                       style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        }
    }
}

// MARK: - Center readouts

/// The gear, huge and italic. "N" is shown in the cool accent.
struct GearIndicator: View {
    var gear: Int
    var size: CGFloat
    var isHot: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            Text("GEAR")
                .font(.system(size: max(9, size * 0.14), weight: .bold).width(.expanded))
                .tracking(1.6)
                .foregroundStyle(Theme.textSecondary)
            Text(gear <= 0 ? "N" : "\(gear)")
                .font(Typography.gear(size))
                .foregroundStyle(gear <= 0 ? Theme.ice : (isHot ? Theme.redline : Theme.textPrimary))
                .shadow(color: (gear <= 0 ? Theme.ice : Theme.redline).opacity(isHot || gear <= 0 ? 0.35 : 0),
                        radius: size * 0.12)
                .frame(height: size * 0.92)
                .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("기어")
        .accessibilityValue(gear <= 0 ? "중립" : "\(gear)단")
    }
}

/// Live RPM digits under the gear.
struct RPMDigits: View {
    var rpm: Double
    var size: CGFloat
    var isActive: Bool
    var isHot: Bool

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: size * 0.22) {
            Text(Int((rpm / 10).rounded() * 10), format: .number.grouping(.never))
                .font(Typography.numeral(size))
                .foregroundStyle(isHot ? Theme.redline : (isActive ? Theme.textPrimary : Theme.textSecondary))
                .frame(minWidth: size * 2.1, alignment: .trailing)
            Text("RPM")
                .font(.system(size: max(9, size * 0.42), weight: .bold).width(.expanded))
                .tracking(1.4)
                .foregroundStyle(Theme.textSecondary)
        }
    }
}
