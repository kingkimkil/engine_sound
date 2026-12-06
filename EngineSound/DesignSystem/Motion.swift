import SwiftUI

/// Motion tokens. Everything that moves for show goes through `Motion.resolve` so that
/// Reduce Motion swaps springs and sweeps for short cross-fades.
enum Motion {
    /// Control state changes (mode switch, press states).
    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.82)
    /// Ignition on/off: a heavier, slightly overshooting spring.
    static let ignition = Animation.spring(response: 0.42, dampingFraction: 0.62)
    /// Throttle fill returning to zero.
    static let release = Animation.spring(response: 0.35, dampingFraction: 0.9)
    /// Cross-fade used in place of movement under Reduce Motion.
    static let fade = Animation.easeInOut(duration: 0.2)

    /// Splash timeline (seconds).
    enum Splash {
        static let sweepUp: ClosedRange<Double> = 0.10...0.55
        static let settle: ClosedRange<Double> = 0.55...0.90
        static let wordmarkIn: ClosedRange<Double> = 0.45...0.85
        static let exit: ClosedRange<Double> = 1.25...1.50
        static let total: Double = 1.5
        static let reducedTotal: Double = 0.9
    }

    /// Shift-light blink rate at the limiter (Hz).
    static let limiterBlinkHz: Double = 8

    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? fade : animation
    }
}

/// Easing helpers for timeline-driven (not SwiftUI-animated) motion.
enum Ease {
    static func progress(_ t: Double, in range: ClosedRange<Double>) -> Double {
        min(max((t - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }
    static func outCubic(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    static func inOutCubic(_ x: Double) -> Double {
        x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }
    static func outBack(_ x: Double) -> Double {
        let c1 = 1.70158, c3 = c1 + 1
        return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }
}
