import XCTest
@testable import EngineSound

final class LoopBlendTests: XCTestCase {
    private var profile: EngineProfile!
    private var blend: LoopBlend!

    override func setUpWithError() throws {
        profile = try TestProfiles.v8()
        blend = LoopBlend(loops: profile.loops)
    }

    func testRateIsTargetOverLoopRPM() {
        XCTAssertEqual(LoopBlend.rate(targetRPM: 3000, loopRPM: 2400), 1.25, accuracy: 1e-12)
        XCTAssertEqual(LoopBlend.rate(targetRPM: 800, loopRPM: 1000), 0.8, accuracy: 1e-12)
        let voices = blend.voices(rpm: 3333, load: 0.4)
        for (voice, loop) in zip(voices, profile.loops) {
            // Loops far from the target are silent; their rate is pinned to the varispeed range.
            XCTAssertEqual(voice.rate, min(max(3333 / loop.rpm, 0.25), 4), accuracy: 1e-12)
        }
    }

    func testEqualPowerSumIsConstantAcrossWholeRange() {
        for load in stride(from: 0.0, through: 1.0, by: 0.1) {
            for rpm in stride(from: 800.0, through: 7000.0, by: 5) {
                let voices = blend.voices(rpm: rpm, load: load)
                let power = voices.reduce(0) { $0 + $1.gain * $1.gain }
                XCTAssertEqual(power, LoopBlend.gainPowerSum, accuracy: 1e-9, "rpm \(rpm) load \(load)")
                XCTAssertLessThanOrEqual(voices.reduce(0) { $0 + $1.gain }, LoopBlend.maxGainSum + 1e-9)

                // Per layer: at most the two loops bracketing rpm sound, and their squared weights
                // add to the layer weight squared.
                for (isLoad, layerWeight) in [(true, sin(load * .pi / 2)), (false, cos(load * .pi / 2))] {
                    let active = zip(voices, profile.loops).filter { $0.1.load == isLoad && $0.0.gain > 1e-12 }
                    XCTAssertLessThanOrEqual(active.count, 2)
                    let layerPower = active.reduce(0) { $0 + $1.0.gain * $1.0.gain }
                    XCTAssertEqual(layerPower, layerWeight * layerWeight, accuracy: 1e-9)
                    for (voice, loop) in active {
                        // PRD: keep varispeed within ~0.8...1.25 by handing over to the neighbour.
                        XCTAssertGreaterThanOrEqual(voice.rate, 0.79, "loop \(loop.file) at \(rpm)")
                        XCTAssertLessThanOrEqual(voice.rate, 1.26, "loop \(loop.file) at \(rpm)")
                    }
                }
            }
        }
    }

    func testAtALoopsOwnRPMOnlyThatLoopSoundsAtRateOne() {
        let voices = blend.voices(rpm: 3050, load: 1)
        for (voice, loop) in zip(voices, profile.loops) {
            if loop.rpm == 3050, loop.load {
                XCTAssertEqual(voice.gain, 1, accuracy: 1e-12)
                XCTAssertEqual(voice.rate, 1, accuracy: 1e-12)
            } else {
                XCTAssertEqual(voice.gain, 0, accuracy: 1e-12)
            }
        }
    }

    func testGainsMoveContinuouslyWithRPM() {
        var previous = blend.voices(rpm: 800, load: 0.5).map(\.gain)
        for rpm in stride(from: 801.0, through: 7000.0, by: 1) {
            let gains = blend.voices(rpm: rpm, load: 0.5).map(\.gain)
            let jump = zip(gains, previous).map { abs($0 - $1) }.max()!
            XCTAssertLessThan(jump, 0.01, "gain jump at \(rpm) rpm")
            previous = gains
        }
    }

    func testPopTriggerFiresOnSharpLiftOnlyAndIsDeterministic() {
        func run(seed: UInt64, liftFrom: Double, rpmFraction: Double) -> Int {
            var trigger = PopTrigger(probability: 1, seed: seed)
            var fired = 0
            for _ in 0..<30 { fired += trigger.update(load: liftFrom, rpmFraction: rpmFraction, dt: 1.0 / 60).count }
            for _ in 0..<60 { fired += trigger.update(load: 0, rpmFraction: rpmFraction, dt: 1.0 / 60).count }
            return fired
        }
        XCTAssertGreaterThanOrEqual(run(seed: 1, liftFrom: 1, rpmFraction: 0.8), 1)
        XCTAssertEqual(run(seed: 1, liftFrom: 1, rpmFraction: 0.8), run(seed: 1, liftFrom: 1, rpmFraction: 0.8))
        XCTAssertEqual(run(seed: 1, liftFrom: 0.3, rpmFraction: 0.8), 0, "gentle lift must not pop")
        XCTAssertEqual(run(seed: 1, liftFrom: 1, rpmFraction: 0.1), 0, "no pops near idle")

        var never = PopTrigger(probability: 0, seed: 3)
        var count = 0
        for _ in 0..<30 { count += never.update(load: 1, rpmFraction: 0.8, dt: 1.0 / 60).count }
        for _ in 0..<60 { count += never.update(load: 0, rpmFraction: 0.8, dt: 1.0 / 60).count }
        XCTAssertEqual(count, 0)
    }
}
