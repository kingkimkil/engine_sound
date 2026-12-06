import XCTest
@testable import EngineSound

@MainActor
final class EngineControllerTests: XCTestCase {
    private func makeController() throws -> EngineController {
        let profile = try TestProfiles.v8()
        return EngineController(profile: profile, makeSynth: {
            try EngineSynth(profile: $0, mode: .offline(sampleRate: 44100, maximumFrameCount: 4096), seed: 1)
        }, usesDisplayLink: false)
    }

    func testNeutralRevFollowsThrottleWhilePlaying() throws {
        let c = try makeController()
        XCTAssertEqual(c.rpm, 800)
        XCTAssertFalse(c.isPlaying)
        c.start()
        XCTAssertTrue(c.isPlaying, c.lastError ?? "")
        c.throttle = 1
        c.tick(dt: 1.0 / 60)
        XCTAssertLessThan(c.rpm, 2000) // inertia
        for _ in 0..<(60 * 4) { c.tick(dt: 1.0 / 60) }
        XCTAssertEqual(c.rpm, 7000, accuracy: 70)
        XCTAssertEqual(c.gear, 0)
        XCTAssertEqual(c.speedKmh, 0)
        c.toggle()
        XCTAssertFalse(c.isPlaying)
        c.toggle()
        XCTAssertTrue(c.isPlaying)
        c.stop()
    }

    func testSimulatedDriveGainsSpeedAndShifts() throws {
        let c = try makeController()
        c.mode = .simulatedDrive
        c.start() // the simulated car only moves while the engine is running
        c.throttle = 1
        var gears = Set<Int>()
        for _ in 0..<(60 * 10) {
            c.tick(dt: 1.0 / 60)
            gears.insert(c.gear)
        }
        XCTAssertGreaterThan(c.speedKmh, 100)
        XCTAssertTrue(gears.isSuperset(of: [1, 2, 3]), "gears seen: \(gears.sorted())")
        XCTAssertGreaterThanOrEqual(c.rpm, 800)
        XCTAssertLessThanOrEqual(c.rpm, 7000)

        // Lifting: drag slows the car.
        let fast = c.speedKmh
        c.throttle = 0
        for _ in 0..<(60 * 3) { c.tick(dt: 1.0 / 60) }
        XCTAssertLessThan(c.speedKmh, fast)

        // Back to neutral rev: car stops, gear N.
        c.mode = .neutralRev
        c.tick(dt: 1.0 / 60)
        XCTAssertEqual(c.speedKmh, 0)
        XCTAssertEqual(c.gear, 0)
    }

    /// The dashboard shows the controller's state, and its mode switch maps both ways.
    func testDashboardSnapshotMirrorsController() throws {
        let c = try makeController()
        var snapshot = DashboardSnapshot(c)
        XCTAssertEqual(snapshot.engineName, "V8")
        XCTAssertEqual(snapshot.cylinders, 8)
        XCTAssertEqual(snapshot.idleRPM, 800)
        XCTAssertEqual(snapshot.redlineRPM, 7000)
        XCTAssertFalse(snapshot.isPlaying)
        XCTAssertEqual(snapshot.rpm, 0, "a stopped engine reads 0 rpm")

        c.start()
        c.throttle = 1
        for _ in 0..<(60 * 4) { c.tick(dt: 1.0 / 60) }
        snapshot = DashboardSnapshot(c)
        XCTAssertTrue(snapshot.isPlaying)
        XCTAssertEqual(snapshot.rpm, c.rpm)
        XCTAssertGreaterThan(snapshot.rpm, 6900)
        XCTAssertEqual(snapshot.gear, 0)
        XCTAssertEqual(snapshot.speedKmh, 0)

        for mode in EngineController.Mode.allCases {
            XCTAssertEqual(DriveMode(mode).controllerMode, mode)
        }
        c.mode = DriveMode.simulatedDrive.controllerMode
        for _ in 0..<(60 * 5) { c.tick(dt: 1.0 / 60) }
        snapshot = DashboardSnapshot(c)
        XCTAssertGreaterThan(snapshot.gear, 0)
        XCTAssertEqual(snapshot.speedKmh, c.speedKmh)
        XCTAssertGreaterThan(snapshot.speedKmh, 10)
        c.stop()
    }

    /// Stopping while the audio engine is interrupted (call, Siri) must stop for good: the end of
    /// the interruption must not bring the sound back behind a STANDBY dashboard.
    func testStopDuringInterruptionDoesNotResumeLater() throws {
        var synth: EngineSynth?
        let profile = try TestProfiles.v8()
        let c = EngineController(profile: profile, makeSynth: {
            let made = try EngineSynth(profile: $0, mode: .offline(sampleRate: 44100, maximumFrameCount: 4096), seed: 1)
            synth = made
            return made
        }, usesDisplayLink: false)
        c.start()
        let engine = try XCTUnwrap(synth)
        XCTAssertTrue(engine.isRunning)

        // Interrupted while playing, then the interruption ends: playback resumes.
        engine.suspendForInterruption()
        XCTAssertFalse(engine.isRunning)
        engine.restartIfNeeded()
        XCTAssertTrue(engine.isRunning)

        // Interrupted, the user taps STOP, then the interruption ends: stays stopped.
        engine.suspendForInterruption()
        c.stop()
        XCTAssertFalse(c.isPlaying)
        engine.restartIfNeeded()
        XCTAssertFalse(engine.isRunning)
    }

    /// Stopping in drive mode parks the simulated car; the dashboard does not keep a stale gear.
    func testStoppingResetsTheSimulatedCar() throws {
        let c = try makeController()
        c.mode = .simulatedDrive
        c.start()
        c.throttle = 1
        for _ in 0..<(60 * 6) { c.tick(dt: 1.0 / 60) }
        XCTAssertGreaterThan(c.speedKmh, 20)
        XCTAssertGreaterThan(c.gear, 0)

        c.stop()
        var stopped = DashboardSnapshot(c)
        XCTAssertEqual(stopped.gear, 0)
        XCTAssertEqual(stopped.speedKmh, 0)
        for _ in 0..<(60 * 2) { c.tick(dt: 1.0 / 60) } // fade-out completes
        XCTAssertEqual(c.speedKmh, 0)
        XCTAssertEqual(c.gear, 0)
        XCTAssertEqual(c.rpm, 800)

        // Tapping START again during a fade keeps playing instead of resetting.
        c.start()
        for _ in 0..<30 { c.tick(dt: 1.0 / 60) }
        c.stop()
        c.start()
        XCTAssertTrue(c.isPlaying)
        for _ in 0..<60 { c.tick(dt: 1.0 / 60) }
        XCTAssertTrue(c.isPlaying)
        stopped = DashboardSnapshot(c)
        XCTAssertTrue(stopped.isPlaying)
    }
}
