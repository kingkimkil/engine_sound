import AVFoundation
import XCTest
@testable import EngineSound

/// Signal checks for rendered audio.
enum AudioChecks {
    /// RMS of consecutive windows (hop = window / 2).
    static func windowRMS(_ x: [Float], window: Int) -> [Float] {
        stride(from: 0, through: x.count - window, by: window / 2).map { start in
            var sum: Float = 0
            for i in start..<(start + window) { sum += x[i] * x[i] }
            return (sum / Float(window)).squareRoot()
        }
    }

    /// Indices of windows quieter than `ratio` x the median of their +-`span` neighbours
    /// (a gap or level collapse, even if not fully silent).
    static func dropoutWindows(_ rms: [Float], span: Int = 12, ratio: Float = 0.3) -> [Int] {
        rms.indices.filter { i in
            let neighbours = rms[max(0, i - span)...min(rms.count - 1, i + span)].sorted()
            return rms[i] < ratio * neighbours[neighbours.count / 2]
        }
    }

    /// Largest |second difference| relative to the RMS of the second difference in the surrounding
    /// +-`halfWindow` samples. Smooth engine audio stays low; a discontinuity (step, gap edge,
    /// buffer glitch) shows up as an isolated spike far above its neighbourhood.
    static func clickScore(_ x: [Float], halfWindow: Int = 441) -> (score: Float, index: Int) {
        guard x.count > 2 * halfWindow + 2 else { return (0, 0) }
        var d2 = [Float](repeating: 0, count: x.count)
        for n in 2..<x.count { d2[n] = x[n] - 2 * x[n - 1] + x[n - 2] }
        var prefix = [Double](repeating: 0, count: x.count + 1)
        for n in 0..<x.count { prefix[n + 1] = prefix[n] + Double(d2[n] * d2[n]) }
        var best: (Float, Int) = (0, 0)
        for n in (halfWindow + 2)..<(x.count - halfWindow) {
            let energy = prefix[n + halfWindow + 1] - prefix[n - halfWindow]
            let localRMS = max(Float((energy / Double(2 * halfWindow + 1)).squareRoot()), 1e-5)
            let score = abs(d2[n]) / localRMS
            if score > best.0 { best = (score, n) }
        }
        return best
    }
}

final class SynthRenderTests: XCTestCase {
    static let sampleRate = 44100.0
    static let framesPerTick: AVAudioFrameCount = 735 // exactly 1/60 s
    static let dt = 1.0 / 60.0
    /// Thresholds for the checks below (see testDetectorsCatchInjectedFaults for sensitivity).
    static let silenceRMS: Float = 0.005      // -46 dBFS in 23 ms windows
    static let clickScoreLimit: Float = 12

    private var profile: EngineProfile!

    override func setUpWithError() throws {
        profile = try TestProfiles.v8()
    }

    private func makeSynth(popProbability: Double = 0.6) throws -> EngineSynth {
        try EngineSynth(profile: profile, mode: .offline(sampleRate: Self.sampleRate, maximumFrameCount: 4096),
                        popProbability: popProbability, seed: 7)
    }

    /// Renders one display frame; returns the left channel.
    private func renderTick(_ synth: EngineSynth, rpm: Double, load: Double, into out: inout [Float],
                            right: inout [Float]) throws {
        synth.update(rpm: rpm, load: load, dt: Self.dt)
        let buffer = try synth.render(frameCount: Self.framesPerTick)
        XCTAssertEqual(buffer.frameLength, Self.framesPerTick)
        let channels = try XCTUnwrap(buffer.floatChannelData)
        out.append(contentsOf: UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
        right.append(contentsOf: UnsafeBufferPointer(start: channels[1], count: Int(buffer.frameLength)))
    }

    /// Phase-1 exit criterion, automated: the throttle slider goes idle -> redline -> idle
    /// (slow sweeps, then abrupt stabs and lifts that trigger pops), then a simulated drive with
    /// gear shifts. The rendered audio must never go silent, never collapse in level and never click.
    func testThrottleSweepRendersWithoutSilenceDropoutsOrClicks() throws {
        let synth = try makeSynth()
        try synth.start()
        let provider = ManualSpeedProvider(mode: .neutralRev, topSpeed: EngineController.topSpeed(for: profile))
        var drivetrain = Drivetrain(profile: profile)
        var left: [Float] = [], right: [Float] = []

        // (frames, throttle at end of segment, mode); throttle ramps linearly within a segment.
        let script: [(Int, Double, EngineController.Mode)] = [
            (30, 0, .neutralRev),     // pre-roll (fade-in), not analysed
            (240, 1, .neutralRev),    // 4 s slider sweep idle -> redline
            (60, 1, .neutralRev),
            (240, 0, .neutralRev),    // 4 s back to idle
            (60, 0, .neutralRev),
            (1, 1, .neutralRev),      // slam open
            (120, 1, .neutralRev),
            (1, 0, .neutralRev),      // snap shut at redline -> pops
            (150, 0, .neutralRev),
            (480, 1, .simulatedDrive), // full-throttle pull through the gears
            (180, 0, .simulatedDrive),
        ]
        var throttle = 0.0
        var maxRPM = 0.0, gears = Set<Int>(), upshifts = 0, lastGear = 0
        for (frames, target, mode) in script {
            provider.mode = mode
            let start = throttle
            for f in 1...frames {
                throttle = start + (target - start) * Double(f) / Double(frames)
                provider.throttle = throttle
                let state = drivetrain.update(provider.advance(by: Self.dt), dt: Self.dt)
                maxRPM = max(maxRPM, state.rpm)
                gears.insert(state.gear)
                if state.gear > lastGear, lastGear > 0 { upshifts += 1 }
                lastGear = state.gear
                try renderTick(synth, rpm: state.rpm, load: state.load, into: &left, right: &right)
            }
        }
        // The script really covers the range.
        XCTAssertGreaterThan(maxRPM, 6950)
        XCTAssertGreaterThanOrEqual(upshifts, 2, "drive section should shift at least twice")
        XCTAssertGreaterThan(synth.popCount, 0, "the snap-shut lift should have produced a pop")

        let analysed = Array(left.dropFirst(30 * Int(Self.framesPerTick)))
        let rms = AudioChecks.windowRMS(analysed, window: 1024)
        let minRMS = rms.min()!
        let dropouts = AudioChecks.dropoutWindows(rms)
        let click = AudioChecks.clickScore(analysed)
        let clickRight = AudioChecks.clickScore(Array(right.dropFirst(30 * Int(Self.framesPerTick))))
        print("sweep: \(analysed.count) samples, min window RMS \(minRMS), median \(rms.sorted()[rms.count / 2]), "
              + "dropouts \(dropouts.count), click score L \(click.score) @\(click.index) R \(clickRight.score), "
              + "peak \(analysed.map(abs).max()!), pops \(synth.popCount)")

        XCTAssertGreaterThan(minRMS, Self.silenceRMS, "silent window at \(rms.firstIndex(of: minRMS)!)")
        XCTAssertTrue(dropouts.isEmpty, "level collapse in windows \(dropouts.prefix(10))")
        XCTAssertLessThan(click.score, Self.clickScoreLimit, "click at sample \(click.index)")
        XCTAssertLessThan(clickRight.score, Self.clickScoreLimit)
    }

    /// Negative controls: the same detectors must flag a small step discontinuity and a short gap
    /// injected into otherwise clean engine audio - otherwise the sweep test proves nothing.
    func testDetectorsCatchInjectedFaults() throws {
        let synth = try makeSynth(popProbability: 0)
        try synth.start()
        var clean: [Float] = [], right: [Float] = []
        for frame in 0..<(60 * 4) {
            let rpm = 800 + 6200 * Double(frame) / 240
            try renderTick(synth, rpm: rpm, load: 0.7, into: &clean, right: &right)
        }
        clean.removeFirst(30 * Int(Self.framesPerTick))
        let rms = AudioChecks.windowRMS(clean, window: 1024)
        XCTAssertLessThan(AudioChecks.clickScore(clean).score, Self.clickScoreLimit)
        XCTAssertTrue(AudioChecks.dropoutWindows(rms).isEmpty)
        let median = rms.sorted()[rms.count / 2]

        // A step as large as the typical signal level (~ -27 dBFS here) from that sample onward.
        // Smaller steps hide under the engine's own high-frequency content, so this is the
        // detector's sensitivity floor: it guarantees no click at or above the signal level.
        var stepped = clean
        let at = clean.count / 2
        for i in at..<stepped.count { stepped[i] += median }
        let stepScore = AudioChecks.clickScore(stepped)
        XCTAssertGreaterThan(stepScore.score, Self.clickScoreLimit, "missed a \(median) step")
        XCTAssertEqual(stepScore.index, at, accuracy: 2)

        // A 10 ms gap (one lost render buffer): its edges register as clicks.
        var gapped = clean
        for i in at..<(at + 441) { gapped[i] = 0 }
        XCTAssertGreaterThan(AudioChecks.clickScore(gapped).score, Self.clickScoreLimit)

        // A 30 ms gap also registers as a level collapse (the RMS windows are 23 ms long).
        var longGap = clean
        for i in at..<(at + 1323) { longGap[i] = 0 }
        let longGapRMS = AudioChecks.windowRMS(longGap, window: 1024)
        XCTAssertFalse(AudioChecks.dropoutWindows(longGapRMS).isEmpty, "missed a 30 ms gap")

        // 50 ms of silence.
        var silent = clean
        for i in at..<(at + 2205) { silent[i] = 0 }
        XCTAssertLessThan(AudioChecks.windowRMS(silent, window: 1024).min()!, Self.silenceRMS)
    }

    /// PRD 7 음량 보호: whatever the requested volume, RPM, load or pops, output stays under the cap.
    func testOutputNeverExceedsMaxVolumeCap() throws {
        let synth = try makeSynth(popProbability: 1)
        synth.volume = 5 // asks for more than allowed; clamped to 1
        XCTAssertEqual(synth.volume, 1)
        try synth.start()
        var left: [Float] = [], right: [Float] = []
        var rng = SplitMix64(seed: 99)
        var rpm = 800.0
        for frame in 0..<(60 * 20) {
            // Worst-case-ish: load near 0.5 (both layers loud), rpm wandering across crossfades,
            // and throttle stabs/lifts every second so pops fire on top.
            if frame % 6 == 0 { rpm = 800 + 6200 * rng.nextUnit() }
            let load = (frame / 30) % 2 == 0 ? 1.0 : (frame % 60 < 45 ? 0.5 : 0.0)
            try renderTick(synth, rpm: rpm, load: load, into: &left, right: &right)
        }
        let peak = max(left.map(abs).max()!, right.map(abs).max()!)
        print("cap test: peak \(peak), cap \(EngineSynth.maxOutputLevel), pops \(synth.popCount)")
        XCTAssertGreaterThan(synth.popCount, 5)
        XCTAssertLessThanOrEqual(peak, EngineSynth.maxOutputLevel)
        XCTAssertGreaterThan(peak, EngineSynth.maxOutputLevel * 0.2, "suspiciously quiet - cap test is vacuous")
    }
}
