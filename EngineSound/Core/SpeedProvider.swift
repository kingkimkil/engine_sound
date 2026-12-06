import Foundation

/// One 60 Hz sample of vehicle motion handed to the drivetrain.
struct SpeedSample: Equatable {
    /// Vehicle speed, m/s (>= 0).
    var speed: Double
    /// Longitudinal acceleration, m/s^2 (negative when slowing).
    var acceleration: Double
    /// Driver throttle 0...1 when the source knows it (manual slider); `nil` for GPS,
    /// in which case the drivetrain derives load from acceleration.
    var throttle: Double?
    /// `true` when the engine is declutched and free-revving (stationary throttle test, F-02).
    var isNeutral: Bool

    static let stopped = SpeedSample(speed: 0, acceleration: 0, throttle: 0, isNeutral: true)
}

/// Source of vehicle motion (PRD section 4, stage 1).
///
/// The caller owns time: `advance(by:)` is called once per display frame with the elapsed
/// seconds, and the provider returns the motion at the end of that step. Providers never read
/// the wall clock, so every implementation is deterministic under test.
///
/// A GPS provider fits the same shape: CoreLocation callbacks (~1 Hz) feed a low-pass filter
/// inside the provider, and `advance(by:)` interpolates between filtered fixes to produce the
/// 60 Hz stream, returning `throttle: nil, isNeutral: false`.
protocol SpeedProvider: AnyObject {
    func advance(by dt: TimeInterval) -> SpeedSample
}

/// Throttle-slider provider for desk testing (F-02) and the phase-1 sound check.
final class ManualSpeedProvider: SpeedProvider {
    enum Mode: String, CaseIterable, Identifiable {
        /// Stationary free-rev: speed 0, gear N, throttle maps idle...redline (engine inertia lives
        /// in the drivetrain).
        case neutralRev
        /// Throttle -> acceleration -> speed, with drag when lifting, so shifts can be heard.
        case simulatedDrive

        var id: String { rawValue }
    }

    var mode: Mode {
        didSet { if mode == .neutralRev { speed = 0; acceleration = 0 } }
    }
    /// 0...1 (clamped).
    var throttle: Double {
        didSet { throttle = min(max(throttle, 0), 1) }
    }
    /// Speed cap of the simulated car, m/s.
    var topSpeed: Double
    /// Full-throttle acceleration at standstill, m/s^2.
    var maxAcceleration: Double = 4.5
    /// Rolling resistance + engine braking when coasting, m/s^2.
    var rollingDrag: Double = 0.35
    /// Aerodynamic drag coefficient, (m/s^2) per (m/s)^2.
    var aeroDrag: Double = 0.00025

    private(set) var speed: Double = 0
    private(set) var acceleration: Double = 0

    init(mode: Mode = .neutralRev, throttle: Double = 0, topSpeed: Double = 70) {
        self.mode = mode
        self.throttle = min(max(throttle, 0), 1)
        self.topSpeed = topSpeed
    }

    func advance(by dt: TimeInterval) -> SpeedSample {
        guard dt > 0 else { return sample }
        switch mode {
        case .neutralRev:
            speed = 0
            acceleration = 0
        case .simulatedDrive:
            let headroom = max(0, 1 - (speed / topSpeed) * (speed / topSpeed))
            let drive = throttle * maxAcceleration * headroom
            let drag = speed > 0 ? rollingDrag * (1 - throttle) + aeroDrag * speed * speed : 0
            let newSpeed = min(max(speed + (drive - drag) * dt, 0), topSpeed)
            acceleration = (newSpeed - speed) / dt
            speed = newSpeed
        }
        return sample
    }

    /// Back to a standstill (the throttle and mode are the user's and stay as they are).
    func reset() {
        speed = 0
        acceleration = 0
    }

    private var sample: SpeedSample {
        SpeedSample(speed: speed, acceleration: acceleration, throttle: throttle, isNeutral: mode == .neutralRev)
    }
}
