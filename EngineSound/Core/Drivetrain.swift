import Foundation

/// Virtual drivetrain (PRD section 4, stage 2): speed -> engine RPM, gear and load.
///
/// Pure value logic: no clocks, no audio. Feed it one `SpeedSample` per frame with the frame's
/// `dt` and read back `state`.
struct Drivetrain {
    struct State: Equatable {
        var rpm: Double
        /// 0 = neutral (free-rev or standstill), 1...gearRatios.count otherwise.
        var gear: Int
        /// Engine load 0...1 (on-throttle vs overrun layer weight).
        var load: Double
        var speed: Double
    }

    /// Below this speed (m/s, ~1 km/h) the car counts as stationary: gear N, idle held.
    static let standstillSpeed = 0.3
    /// Free-rev time constants (s): the engine spins up faster than it coasts down.
    static let revUpTimeConstant = 0.28
    static let revDownTimeConstant = 0.55
    /// Minimum time between two shifts (s).
    static let minShiftInterval = 0.8
    /// An upshift must leave at least this much RPM above `shiftDownRPM`, and a downshift must
    /// land at least this much below the current upshift point - otherwise the box would hunt.
    static let shiftHysteresisRPM = 150.0
    /// GPS-only: acceleration (m/s^2) that maps to full load.
    static let fullLoadAcceleration = 3.0

    let profile: EngineProfile
    private(set) var state: State
    private var timeSinceShift = Double.infinity

    init(profile: EngineProfile) {
        self.profile = profile
        state = State(rpm: profile.idleRPM, gear: 0, load: 0, speed: 0)
    }

    // MARK: Formulas

    /// RPM = 60 v / (2 pi r) * g * f   (v m/s, r m)
    static func rpm(speed: Double, gearRatio: Double, finalDrive: Double, tireRadius: Double) -> Double {
        60 * speed / (2 * Double.pi * tireRadius) * gearRatio * finalDrive
    }

    /// Four-stroke firing frequency f = RPM / 60 * N / 2 (Hz).
    static func firingFrequency(rpm: Double, cylinders: Int) -> Double {
        rpm / 60 * Double(cylinders) / 2
    }

    /// Unclamped engine RPM the wheels impose in `gear` (1-based).
    func wheelRPM(speed: Double, gear: Int) -> Double {
        Self.rpm(speed: speed, gearRatio: profile.gearRatios[gear - 1],
                 finalDrive: profile.finalDrive, tireRadius: profile.tireRadius)
    }

    // MARK: Update

    @discardableResult
    mutating func update(_ sample: SpeedSample, dt: Double) -> State {
        let dt = max(dt, 0)
        timeSinceShift += dt
        let throttle = sample.throttle.map { min(max($0, 0), 1) }
        let speed = max(sample.speed, 0)
        state.speed = speed
        state.load = throttle ?? min(max(0.25 + sample.acceleration / Self.fullLoadAcceleration, 0), 1)

        if sample.isNeutral || speed < Self.standstillSpeed {
            // Declutched: the engine follows the throttle with inertia. At a standstill in drive
            // (clutch in, waiting) the target is idle.
            let t = sample.isNeutral ? (throttle ?? 0) : 0
            let target = profile.idleRPM + t * (profile.redlineRPM - profile.idleRPM)
            let tau = target > state.rpm ? Self.revUpTimeConstant : Self.revDownTimeConstant
            state.rpm += (target - state.rpm) * (1 - exp(-dt / tau))
            state.gear = 0
        } else {
            let upAt = profile.shiftUpRPM.at(throttle: throttle ?? state.load)
            if state.gear == 0 {
                state.gear = initialGear(speed: speed, upAt: upAt)
            } else if timeSinceShift >= Self.minShiftInterval {
                shiftIfNeeded(speed: speed, upAt: upAt)
            }
            state.rpm = wheelRPM(speed: speed, gear: state.gear)
        }
        state.rpm = min(max(state.rpm, profile.idleRPM), profile.redlineRPM)
        return state
    }

    /// Lowest gear whose RPM is under the current upshift point - the gear the car would be in
    /// had it accelerated through the box (used when motion starts or a provider joins mid-drive).
    private func initialGear(speed: Double, upAt: Double) -> Int {
        for gear in 1...profile.gearRatios.count where wheelRPM(speed: speed, gear: gear) < upAt {
            return gear
        }
        return profile.gearRatios.count
    }

    private mutating func shiftIfNeeded(speed: Double, upAt: Double) {
        let gear = state.gear
        let current = wheelRPM(speed: speed, gear: gear)
        if gear < profile.gearRatios.count, current > upAt,
           wheelRPM(speed: speed, gear: gear + 1) >= profile.shiftDownRPM + Self.shiftHysteresisRPM {
            state.gear = gear + 1
            timeSinceShift = 0
        } else if gear > 1, current < profile.shiftDownRPM,
                  wheelRPM(speed: speed, gear: gear - 1) <= upAt - Self.shiftHysteresisRPM {
            state.gear = gear - 1
            timeSinceShift = 0
        }
    }
}
