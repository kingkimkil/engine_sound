import Foundation
import Observation
import QuartzCore

/// Facade the UI binds to: speed provider -> drivetrain -> synth, advanced once per frame.
///
/// `tick(dt:)` is the only place time advances. While playing, a `CADisplayLink` calls it at
/// ~60 Hz with the measured frame duration; tests call it directly.
@MainActor
@Observable
final class EngineController {
    typealias Mode = ManualSpeedProvider.Mode

    private(set) var profile: EngineProfile
    private(set) var rpm: Double
    /// 0 = N.
    private(set) var gear: Int = 0
    private(set) var speedKmh: Double = 0
    /// Engine load 0...1 from the drivetrain.
    private(set) var load: Double = 0
    private(set) var isPlaying = false
    /// Last audio start failure, for display.
    private(set) var lastError: String?

    /// Throttle slider, 0...1 (out-of-range values are clamped downstream).
    var throttle: Double = 0 {
        didSet { provider.throttle = throttle }
    }

    var mode: Mode = .neutralRev {
        didSet { provider.mode = mode }
    }

    /// Engine sound volume 0...1 (always under `EngineSynth.maxOutputLevel`).
    var volume: Double = 1 {
        didSet { synth?.volume = volume }
    }

    @ObservationIgnored private let provider: ManualSpeedProvider
    @ObservationIgnored private var drivetrain: Drivetrain
    @ObservationIgnored private var synth: EngineSynth?
    @ObservationIgnored private let makeSynth: (EngineProfile) throws -> EngineSynth
    @ObservationIgnored private let usesDisplayLink: Bool
    @ObservationIgnored private var displayLink: DisplayLinkDriver?

    /// - Parameters:
    ///   - makeSynth: builds the synth on first `start()` (default: realtime device output).
    ///   - usesDisplayLink: `false` in tests, which drive `tick(dt:)` themselves.
    init(profile: EngineProfile,
         makeSynth: @escaping (EngineProfile) throws -> EngineSynth = { try EngineSynth(profile: $0) },
         usesDisplayLink: Bool = true) {
        self.profile = profile
        self.makeSynth = makeSynth
        self.usesDisplayLink = usesDisplayLink
        rpm = profile.idleRPM
        drivetrain = Drivetrain(profile: profile)
        provider = ManualSpeedProvider(mode: .neutralRev, topSpeed: Self.topSpeed(for: profile))
    }

    /// Controller for the first engine bundled under `Engines/`.
    static func makeDefault(bundle: Bundle = .main) throws -> EngineController {
        let profiles = try EngineProfileLoader.loadAll(bundle: bundle)
        guard let first = profiles.first(where: { $0.id == "v8" }) ?? profiles.first else {
            throw EngineProfileError.enginesFolderMissing
        }
        return EngineController(profile: first)
    }

    /// Speed at redline in top gear, capped at 250 km/h.
    nonisolated static func topSpeed(for profile: EngineProfile) -> Double {
        let perMS = Drivetrain.rpm(speed: 1, gearRatio: profile.gearRatios.last ?? 1,
                                   finalDrive: profile.finalDrive, tireRadius: profile.tireRadius)
        return min(profile.redlineRPM / perMS, 250 / 3.6)
    }

    func start() {
        guard !isPlaying else { return }
        do {
            let synth = try self.synth ?? makeSynth(profile)
            synth.onRestartFailure = { [weak self] error in
                MainActor.assumeIsolated {
                    self?.isPlaying = false
                    self?.lastError = String(describing: error)
                }
            }
            synth.volume = volume
            self.synth = synth
            try synth.start()
            isPlaying = true
            lastError = nil
            startDisplayLink()
        } catch {
            lastError = String(describing: error)
            isPlaying = false
        }
    }

    /// Fades the sound out; the display link keeps ticking until the fade is done.
    func stop() {
        guard isPlaying else { return }
        isPlaying = false
        synth?.fadeOutAndStop()
        // No fade to wait for (interrupted, or no display link): settle immediately.
        if !(synth?.isRunning ?? false) { tick(dt: 0) }
    }

    /// Engine off: the simulated car is parked again, so the next start begins from idle.
    private func resetSimulation() {
        provider.reset()
        drivetrain = Drivetrain(profile: profile)
        rpm = profile.idleRPM
        gear = 0
        load = 0
        speedKmh = 0
    }

    func toggle() {
        isPlaying ? stop() : start()
    }

    /// Advances provider, drivetrain and synth by `dt` seconds.
    func tick(dt: Double) {
        let dt = min(max(dt, 0), 0.1) // a stalled frame must not teleport the car
        let sample = provider.advance(by: dt)
        let state = drivetrain.update(sample, dt: dt)
        rpm = state.rpm
        gear = state.gear
        load = state.load
        speedKmh = state.speed * 3.6
        if let synth, synth.isRunning {
            synth.update(rpm: state.rpm, load: state.load, dt: dt)
        }
        if !isPlaying, !(synth?.isRunning ?? false) {
            displayLink?.invalidate()
            displayLink = nil
            resetSimulation()
        }
    }

    private func startDisplayLink() {
        guard usesDisplayLink, displayLink == nil else { return }
        displayLink = DisplayLinkDriver { [weak self] dt in
            MainActor.assumeIsolated { self?.tick(dt: dt) }
        }
    }
}

/// Wraps `CADisplayLink` (which needs an NSObject target) and reports frame durations.
private final class DisplayLinkDriver: NSObject {
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?
    private let onFrame: (Double) -> Void

    init(onFrame: @escaping (Double) -> Void) {
        self.onFrame = onFrame
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func frame(_ link: CADisplayLink) {
        defer { lastTimestamp = link.timestamp }
        guard let last = lastTimestamp else { return }
        onFrame(link.timestamp - last)
    }

    func invalidate() {
        link?.invalidate()
        link = nil
    }
}
