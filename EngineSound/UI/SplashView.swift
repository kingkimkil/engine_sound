import SwiftUI

/// Animated intro (~1.5 s): the tach mark — exactly where the static launch screen left it —
/// revs to the redline and settles at idle, speed streaks cross the screen, the wordmark slides
/// in, then everything fades to carbon and `onFinished` is called.
///
/// Reduce Motion: no sweep or streaks; the mark lights to idle and the wordmark fades in (0.9 s).
struct SplashView: View {
    var onFinished: () -> Void

    /// Debug/screenshot hook: render a fixed point of the timeline and never finish.
    var frozenAt: Double?

    init(onFinished: @escaping () -> Void) {
        self.onFinished = onFinished
        self.frozenAt = nil
    }

    init(frozenAt: Double) {
        self.onFinished = {}
        self.frozenAt = frozenAt
    }

    /// Point size of the mark. Must equal the LaunchLogo image's 1x size (200 pt).
    static let markSize: CGFloat = 200

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var peaked = false

    var body: some View {
        TimelineView(.animation(paused: frozenAt != nil)) { tl in
            let t = frozenAt ?? tl.date.timeIntervalSince(start)
            frame(at: t)
        }
        .background(Theme.carbon0)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.8), trigger: peaked)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Brand.spokenName)
        .task {
            guard frozenAt == nil else { return }
            start = Date()
            if !reduceMotion {
                try? await Task.sleep(for: .seconds(Motion.Splash.sweepUp.upperBound))
                peaked = true
                try? await Task.sleep(for: .seconds(Motion.Splash.total - Motion.Splash.sweepUp.upperBound))
            } else {
                try? await Task.sleep(for: .seconds(Motion.Splash.reducedTotal))
            }
            onFinished()
        }
    }

    // MARK: Timeline

    private func frame(at t: Double) -> some View {
        let s = Motion.Splash.self
        let needle: Double
        let wordIn: Double
        let exit: Double
        if reduceMotion {
            needle = 0.32 * Ease.outCubic(Ease.progress(t, in: 0.0...0.3))
            wordIn = Ease.progress(t, in: 0.1...0.45)
            exit = Ease.progress(t, in: 0.65...0.9)
        } else {
            let up = Ease.outCubic(Ease.progress(t, in: s.sweepUp))
            let down = Ease.inOutCubic(Ease.progress(t, in: s.settle))
            needle = up - (1 - 0.32) * down
            wordIn = Ease.outCubic(Ease.progress(t, in: s.wordmarkIn))
            exit = Ease.inOutCubic(Ease.progress(t, in: s.exit))
        }
        let streak = reduceMotion ? 0 : Ease.progress(t, in: 0.30...0.80)

        return GeometryReader { geo in
            ZStack {
                // Heat bloom that rises with the revs (a cheap radial, not a blur)
                RadialGradient(colors: [Theme.redline.opacity(0.22 * needle), .clear],
                               center: .center, startRadius: 0, endRadius: geo.size.width * 0.75)

                if streak > 0 && streak < 1 {
                    SplashStreaks(progress: streak, size: geo.size)
                }

                BrandMark(lit: needle, needle: needle, glow: true)
                    .frame(width: Self.markSize, height: Self.markSize)
                    .scaleEffect(1 + 0.04 * exit)

                VStack(spacing: Spacing.s) {
                    Wordmark(size: 46)
                    Text(Brand.tagline)
                        .font(.system(size: 12, weight: .bold).width(.expanded))
                        .tracking(4 + 3 * wordIn)
                        .foregroundStyle(Theme.textSecondary)
                }
                .fixedSize()
                .opacity(wordIn)
                .offset(x: reduceMotion ? 0 : -36 * (1 - wordIn), y: Self.markSize * 0.5 + 56)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .opacity(1 - exit)
        }
    }
}

/// Horizontal red/white streaks that shoot across behind the mark at the rev peak.
private struct SplashStreaks: View {
    var progress: Double
    var size: CGSize

    private static let lines: [(y: CGFloat, len: CGFloat, delay: Double, white: Bool)] = [
        (-0.16, 0.55, 0.00, false), (-0.07, 0.35, 0.12, true), (0.03, 0.70, 0.05, false),
        (0.11, 0.30, 0.20, true), (0.19, 0.45, 0.10, false),
    ]

    var body: some View {
        Canvas { ctx, sz in
            for l in Self.lines {
                let p = min(max((progress - l.delay) / (1 - l.delay), 0), 1)
                guard p > 0 && p < 1 else { continue }
                let len = sz.width * l.len
                let x = -len + (sz.width + len * 2) * Ease.inOutCubic(p)
                let y = sz.height / 2 + sz.height * l.y * 0.5
                let rect = CGRect(x: x - len, y: y, width: len, height: l.white ? 1.5 : 3)
                let color = l.white ? Color.white.opacity(0.35) : Theme.redline.opacity(0.75)
                ctx.fill(Path(rect), with: .linearGradient(
                    Gradient(colors: [color.opacity(0), color]),
                    startPoint: CGPoint(x: rect.minX, y: y), endPoint: CGPoint(x: rect.maxX, y: y)))
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}
