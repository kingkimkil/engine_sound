import Foundation

/// Pure crossfade math for the loop bank (no audio objects, unit-testable).
///
/// Crossfade law: **equal-power**. Within a layer, the two RPM-adjacent loops get
/// `cos(x * pi/2)` and `sin(x * pi/2)`, where `x` is the target's position between the two loop
/// RPMs on a log scale. The on-load / off-load layers get `sin(load * pi/2)` / `cos(load * pi/2)`.
/// So the **sum of squared gains is always exactly 1** (`LoopBlend.gainPowerSum`). Equal-power
/// is right here because neighbouring loops are different recordings (uncorrelated), so their
/// powers - not amplitudes - add; a linear fade would dip ~3 dB mid-crossfade.
/// The sum of plain gains is therefore at most 2 (two layers x two loops at sqrt(1/2) each),
/// which `EngineSynth` uses for its hard output-level bound.
struct LoopBlend {
    struct Voice: Equatable {
        var gain: Double
        /// Varispeed rate = target RPM / loop RPM, clamped to the varispeed range.
        var rate: Double
    }

    static let gainPowerSum = 1.0
    static let maxGainSum = 2.0
    /// AVAudioUnitVarispeed's documented range.
    static let rateRange: ClosedRange<Double> = 0.25...4.0

    /// RPM per loop, in the same order as the profile's `loops`.
    let loopRPMs: [Double]
    let loopIsLoad: [Bool]
    private let onIndices: [Int]
    private let offIndices: [Int]

    init(loops: [EngineProfile.Loop]) {
        loopRPMs = loops.map(\.rpm)
        loopIsLoad = loops.map(\.load)
        onIndices = loops.indices.filter { loops[$0].load }.sorted { loops[$0].rpm < loops[$1].rpm }
        offIndices = loops.indices.filter { !loops[$0].load }.sorted { loops[$0].rpm < loops[$1].rpm }
    }

    static func rate(targetRPM: Double, loopRPM: Double) -> Double {
        min(max(targetRPM / loopRPM, rateRange.lowerBound), rateRange.upperBound)
    }

    /// Gain and rate for every loop (indexed like the profile's `loops`).
    func voices(rpm: Double, load: Double) -> [Voice] {
        var gains = [Double](repeating: 0, count: loopRPMs.count)
        let load = min(max(load, 0), 1)
        var onWeight = sin(load * .pi / 2)
        var offWeight = cos(load * .pi / 2)
        // A profile with only one layer gives that layer the full weight.
        if onIndices.isEmpty { onWeight = 0; offWeight = 1 }
        if offIndices.isEmpty { onWeight = 1; offWeight = 0 }
        for (indices, layerWeight) in [(onIndices, onWeight), (offIndices, offWeight)] where !indices.isEmpty {
            for (index, weight) in Self.adjacentWeights(rpm: rpm, sortedRPMs: indices.map { loopRPMs[$0] }) {
                gains[indices[index]] += weight * layerWeight
            }
        }
        return zip(gains, loopRPMs).map { Voice(gain: $0, rate: Self.rate(targetRPM: rpm, loopRPM: $1)) }
    }

    /// Equal-power weights of the (at most two) loops bracketing `rpm`; indices into `sortedRPMs`.
    static func adjacentWeights(rpm: Double, sortedRPMs: [Double]) -> [(Int, Double)] {
        guard let first = sortedRPMs.first, let last = sortedRPMs.last else { return [] }
        if rpm <= first { return [(0, 1)] }
        if rpm >= last { return [(sortedRPMs.count - 1, 1)] }
        let upper = sortedRPMs.firstIndex { $0 > rpm }!
        let lower = upper - 1
        let x = log(rpm / sortedRPMs[lower]) / log(sortedRPMs[upper] / sortedRPMs[lower])
        return [(lower, cos(x * .pi / 2)), (upper, sin(x * .pi / 2))]
    }
}

/// First-order smoothing toward a target, frame-rate independent.
struct Smoothed {
    var value: Double
    let timeConstant: Double

    mutating func step(toward target: Double, dt: Double) -> Double {
        guard timeConstant > 0 else { value = target; return value }
        value += (target - value) * (1 - exp(-max(dt, 0) / timeConstant))
        return value
    }
}

/// Decides when to fire an overrun pop (PRD 4.3): on a sharp throttle lift at speed,
/// with some probability, after a short random delay. Deterministic for a given seed.
struct PopTrigger {
    /// Load drop (within `window`) that counts as a sharp lift.
    var liftThreshold = 0.5
    var window = 0.25
    /// Engine must be above this fraction of the idle...redline span.
    var minRPMFraction = 0.35
    var probability: Double
    private var rng: SplitMix64
    private var recentPeak = 0.0
    private var peakAge = 0.0
    private var pending: [Double] = []

    init(probability: Double = 0.6, seed: UInt64) {
        self.probability = probability
        rng = SplitMix64(seed: seed)
    }

    /// Returns the number of pops to start during this frame (0, 1 or more) and the gain for each.
    mutating func update(load: Double, rpmFraction: Double, dt: Double) -> [Double] {
        peakAge += dt
        if load >= recentPeak || peakAge > window {
            recentPeak = load
            peakAge = 0
        }
        if recentPeak - load >= liftThreshold, rpmFraction >= minRPMFraction {
            recentPeak = load  // consume the lift
            if rng.nextUnit() < probability {
                let count = 1 + Int(rng.nextUnit() * 3) // 1...3 pops
                var t = 0.04 + 0.12 * rng.nextUnit()
                for _ in 0..<count {
                    pending.append(t)
                    t += 0.06 + 0.2 * rng.nextUnit()
                }
            }
        }
        var fired: [Double] = []
        pending = pending.compactMap { remaining in
            let left = remaining - dt
            if left <= 0 { fired.append(0.55 + 0.45 * rng.nextUnit()); return nil }
            return left
        }
        return fired
    }
}

/// Small deterministic PRNG so pops are reproducible in tests.
struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in [0, 1).
    mutating func nextUnit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
