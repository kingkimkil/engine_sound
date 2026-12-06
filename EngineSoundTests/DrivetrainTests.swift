import XCTest
@testable import EngineSound

final class DrivetrainTests: XCTestCase {
    private let dt = 1.0 / 60.0
    private var profile: EngineProfile!

    override func setUpWithError() throws {
        profile = try TestProfiles.v8()
    }

    /// Independent restatement of RPM = 60 v / (2 pi r) * g * f for expected values.
    private func expectedRPM(speed: Double, ratio: Double) -> Double {
        let wheelRevsPerMinute = speed / (2 * 3.141592653589793 * 0.33) * 60
        return wheelRevsPerMinute * ratio * 3.4
    }

    private func drive(_ speed: Double, throttle: Double) -> SpeedSample {
        SpeedSample(speed: speed, acceleration: 0, throttle: throttle, isNeutral: false)
    }

    func testRPMFormulaMatchesHandComputedValue() {
        // 60 * 20 / (2 * pi * 0.33) * 2.3 * 3.4 = 4525.7878...
        XCTAssertEqual(Drivetrain.rpm(speed: 20, gearRatio: 2.3, finalDrive: 3.4, tireRadius: 0.33),
                       4525.7878, accuracy: 0.001)
        // 1 m/s in first: 373.8694...
        XCTAssertEqual(Drivetrain.rpm(speed: 1, gearRatio: 3.8, finalDrive: 3.4, tireRadius: 0.33),
                       373.8694, accuracy: 0.001)
    }

    func testFiringFrequencyW16At6750Is900Hz() {
        XCTAssertEqual(Drivetrain.firingFrequency(rpm: 6750, cylinders: 16), 900, accuracy: 1e-9)
        XCTAssertEqual(Drivetrain.firingFrequency(rpm: 3000, cylinders: 8), 200, accuracy: 1e-9)
    }

    func testUpshiftAboveThrottleDependentPointWithRatioDrop() {
        var dt = Drivetrain(profile: profile)
        let throttle = 0.5
        let upAt = 2500 + 0.5 * (6500 - 2500) // 4500
        var speed = 1.0
        dt.update(drive(speed, throttle: throttle), dt: self.dt)
        XCTAssertEqual(dt.state.gear, 1)

        var shifted = false
        while speed < 40 {
            speed += 0.05
            let gearOneRPM = expectedRPM(speed: speed, ratio: 3.8)
            let state = dt.update(drive(speed, throttle: throttle), dt: self.dt)
            if gearOneRPM <= upAt {
                XCTAssertEqual(state.gear, 1, "shifted early at \(gearOneRPM) rpm")
                // Below idle speed in first the engine is held at idle (800 rpm).
                XCTAssertEqual(state.rpm, max(gearOneRPM, 800), accuracy: 1e-6)
            } else {
                XCTAssertEqual(state.gear, 2, "no upshift at \(gearOneRPM) rpm (> \(upAt))")
                XCTAssertEqual(state.rpm, expectedRPM(speed: speed, ratio: 2.3), accuracy: 1e-6)
                XCTAssertEqual(gearOneRPM / state.rpm, 3.8 / 2.3, accuracy: 1e-9)
                shifted = true
                break
            }
        }
        XCTAssertTrue(shifted)

        // Lower throttle -> earlier upshift.
        var light = Drivetrain(profile: profile)
        speed = 1
        light.update(drive(speed, throttle: 0), dt: self.dt)
        while light.state.gear == 1 { speed += 0.05; light.update(drive(speed, throttle: 0), dt: self.dt) }
        XCTAssertEqual(expectedRPM(speed: speed, ratio: 3.8), 2500, accuracy: 25)
    }

    func testDownshiftBelowShiftDownRPMWithRatioJump() {
        var dt = Drivetrain(profile: profile)
        // Start rolling at a speed where 2nd is the natural gear at zero throttle.
        var speed = 8.0
        dt.update(drive(speed, throttle: 0), dt: self.dt)
        XCTAssertEqual(dt.state.gear, 2)
        for _ in 0..<60 { dt.update(drive(speed, throttle: 0), dt: self.dt) } // pass the shift dwell

        var downshifted = false
        while speed > 1 {
            speed -= 0.02
            let gearTwoRPM = expectedRPM(speed: speed, ratio: 2.3)
            let state = dt.update(drive(speed, throttle: 0), dt: self.dt)
            if gearTwoRPM >= 1300 {
                XCTAssertEqual(state.gear, 2, "downshifted early at \(gearTwoRPM)")
            } else {
                XCTAssertEqual(state.gear, 1, "no downshift at \(gearTwoRPM) rpm (< 1300)")
                XCTAssertEqual(state.rpm / gearTwoRPM, 3.8 / 2.3, accuracy: 1e-9)
                downshifted = true
                break
            }
        }
        XCTAssertTrue(downshifted)
    }

    func testNoGearHuntingAroundShiftPoints() {
        // Accelerate into the 1->2 point (4500 rpm at throttle 0.5), then hover around it with a
        // +-3% speed wobble for 10 s: exactly one upshift, never back.
        var dt = Drivetrain(profile: profile)
        let center = 4500 / expectedRPM(speed: 1, ratio: 3.8)
        var speed = 1.0
        var gears: [Int] = []
        while speed < center * 0.97 {
            speed += 0.05
            gears.append(dt.update(drive(speed, throttle: 0.5), dt: self.dt).gear)
        }
        for frame in 0..<(60 * 10) {
            speed = center * (1 + 0.03 * sin(Double(frame) / 15))
            gears.append(dt.update(drive(speed, throttle: 0.5), dt: self.dt).gear)
        }
        XCTAssertEqual(shiftCount(gears), 1)
        XCTAssertEqual(gears.last, 2)

        // Decelerate into the 2->1 point (1300 rpm in 2nd) and hover there: one downshift only.
        var low = Drivetrain(profile: profile)
        let lowCenter = 1300 / expectedRPM(speed: 1, ratio: 2.3)
        speed = 8
        gears = []
        for _ in 0..<60 { gears.append(low.update(drive(speed, throttle: 0), dt: self.dt).gear) }
        while speed > lowCenter * 1.03 {
            speed -= 0.02
            gears.append(low.update(drive(speed, throttle: 0), dt: self.dt).gear)
        }
        for frame in 0..<(60 * 10) {
            speed = lowCenter * (1 + 0.03 * sin(Double(frame) / 15))
            gears.append(low.update(drive(speed, throttle: 0), dt: self.dt).gear)
        }
        XCTAssertEqual(gears.first, 2)
        XCTAssertEqual(shiftCount(gears), 1)
        XCTAssertEqual(gears.last, 1)

        // Flapping the throttle 0 <-> 1 at constant speed: one lift-off upshift, no ping-pong.
        var flap = Drivetrain(profile: profile)
        gears = []
        for frame in 0..<(60 * 10) {
            let throttle = (frame / 30) % 2 == 0 ? 1.0 : 0.0
            gears.append(flap.update(drive(10, throttle: throttle), dt: self.dt).gear)
        }
        XCTAssertLessThanOrEqual(shiftCount(gears), 1)
    }

    private func shiftCount(_ gears: [Int]) -> Int {
        zip(gears, gears.dropFirst()).filter { $0 != $1 && $0 != 0 }.count
    }

    func testRPMStaysWithinIdleAndRedlineAndIdlesAtStandstill() {
        var dt = Drivetrain(profile: profile)
        let provider = ManualSpeedProvider(mode: .simulatedDrive, topSpeed: EngineController.topSpeed(for: profile))
        var rng = SplitMix64(seed: 42)
        for frame in 0..<(60 * 120) {
            if frame % 45 == 0 { provider.throttle = rng.nextUnit() > 0.3 ? rng.nextUnit() : 0 }
            if frame % 900 == 0 { provider.mode = rng.nextUnit() > 0.5 ? .simulatedDrive : .neutralRev }
            let sample = provider.advance(by: self.dt)
            let state = dt.update(sample, dt: self.dt)
            XCTAssertGreaterThanOrEqual(state.rpm, 800)
            XCTAssertLessThanOrEqual(state.rpm, 7000)
            if sample.speed < Drivetrain.standstillSpeed { XCTAssertEqual(state.gear, 0) }
        }

        // Standing still in drive with the throttle closed settles at idle.
        var still = Drivetrain(profile: profile)
        for _ in 0..<(60 * 3) { still.update(drive(0, throttle: 0), dt: self.dt) }
        XCTAssertEqual(still.state.rpm, 800, accuracy: 1)
        XCTAssertEqual(still.state.gear, 0)

        // Flat out in top gear beyond redline speed is clamped to redline.
        var fast = Drivetrain(profile: profile)
        let state = fast.update(drive(120, throttle: 1), dt: self.dt)
        XCTAssertEqual(state.gear, 6)
        XCTAssertEqual(state.rpm, 7000)
    }

    func testNeutralThrottleMapsIdleToRedlineWithInertia() {
        let neutral = { (t: Double) in SpeedSample(speed: 0, acceleration: 0, throttle: t, isNeutral: true) }

        for (throttle, target) in [(0.0, 800.0), (0.5, 3900.0), (1.0, 7000.0)] {
            var dt = Drivetrain(profile: profile)
            let first = dt.update(neutral(throttle), dt: self.dt)
            XCTAssertEqual(first.gear, 0)
            if throttle > 0 {
                // Not an instant jump: one frame covers only a small part of the way.
                XCTAssertLessThan(first.rpm - 800, 0.1 * (target - 800))
                XCTAssertGreaterThan(first.rpm, 800)
            }
            var previous = first.rpm
            for _ in 0..<(60 * 4) {
                let rpm = dt.update(neutral(throttle), dt: self.dt).rpm
                XCTAssertGreaterThanOrEqual(rpm, previous - 1e-9) // rises monotonically
                previous = rpm
            }
            XCTAssertEqual(previous, target, accuracy: target * 0.01)
        }

        // Releasing from redline falls back to idle, more slowly than it rose.
        var dt = Drivetrain(profile: profile)
        var riseFrames = 0
        while dt.update(neutral(1), dt: self.dt).rpm < 6500 { riseFrames += 1 }
        for _ in 0..<(60 * 3) { dt.update(neutral(1), dt: self.dt) }
        var fallFrames = 0
        while dt.update(neutral(0), dt: self.dt).rpm > 1300 { fallFrames += 1 }
        XCTAssertGreaterThan(fallFrames, riseFrames)
        for _ in 0..<(60 * 5) { dt.update(neutral(0), dt: self.dt) }
        XCTAssertEqual(dt.state.rpm, 800, accuracy: 8)
    }

    func testLoadFollowsThrottleOrAcceleration() {
        var dt = Drivetrain(profile: profile)
        XCTAssertEqual(dt.update(drive(10, throttle: 0.7), dt: self.dt).load, 0.7, accuracy: 1e-12)
        // GPS-style sample without throttle: load from acceleration.
        let hard = SpeedSample(speed: 10, acceleration: 3, throttle: nil, isNeutral: false)
        XCTAssertEqual(dt.update(hard, dt: self.dt).load, 1)
        let coast = SpeedSample(speed: 10, acceleration: -1, throttle: nil, isNeutral: false)
        XCTAssertEqual(dt.update(coast, dt: self.dt).load, 0)
    }
}
