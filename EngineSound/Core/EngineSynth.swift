import AVFoundation

/// Sound engine (PRD section 4, stage 3).
///
/// Graph, one chain per profile loop:
/// `AVAudioPlayerNode (looping buffer) -> AVAudioUnitVarispeed -> AVAudioMixerNode (fader) -> mainMixerNode`
/// plus one pop player straight into the main mixer.
///
/// The per-loop fader mixer exists because AVAudioMixing volume set on a player does not pass
/// through an effect node to the mixer downstream (AVAudioMixing.h: "effect nodes cannot talk to
/// their downstream mixer"), so the crossfade gain is applied after the varispeed instead.
/// Varispeed (not TimePitch) is used because it shifts speed and pitch together (PRD section 5).
///
/// All loops play continuously; `update(rpm:load:dt:)` - called once per display frame - smooths
/// RPM, load and volume, then sets each chain's rate and gain from `LoopBlend`.
///
/// Output level cap (PRD section 7, 음량 보호): the main mixer's volume is scaled so that the
/// worst-case sum of every simultaneously sounding source (measured file peaks x the largest
/// possible equal-power gains, plus one pop) stays below `maxOutputLevel`. The cap therefore
/// holds by construction, whatever the user volume, RPM or load.
final class EngineSynth {
    enum Mode {
        /// Plays through the device with an `AVAudioSession` (.playback, .mixWithOthers).
        case realtime
        /// Offline manual rendering (tests); pull audio with `render(frameCount:)`.
        case offline(sampleRate: Double, maximumFrameCount: AVAudioFrameCount)
    }

    enum SynthError: Error {
        case missingFile(String)
        case unreadableFile(String)
        case notOffline
        case renderFailed(String)
    }

    /// Hard ceiling on the output sample magnitude (linear, ~ -3 dBFS).
    static let maxOutputLevel: Float = 0.7
    /// Extra headroom for resampler overshoot.
    static let resamplerMargin: Float = 1.08
    static let rpmTimeConstant = 0.04
    static let loadTimeConstant = 0.12
    static let volumeTimeConstant = 0.08
    /// Pop loudness relative to the loops' full-scale gain.
    static let popLevel: Float = 0.8

    let profile: EngineProfile
    let mode: Mode
    /// User volume 0...1 (clamped). Smoothed toward per frame; scaled by the output cap.
    var volume: Double = 1 {
        didSet { volume = min(max(volume, 0), 1) }
    }
    private(set) var smoothedRPM: Smoothed
    private(set) var smoothedLoad: Smoothed
    private var smoothedVolume: Smoothed
    /// Main-mixer scale that enforces `maxOutputLevel`; see type comment.
    let outputScale: Float

    private let engine = AVAudioEngine()
    private struct Voice {
        let player: AVAudioPlayerNode
        let varispeed: AVAudioUnitVarispeed
        let fader: AVAudioMixerNode
        let buffer: AVAudioPCMBuffer
    }
    private var voices: [Voice] = []
    private let popPlayer = AVAudioPlayerNode()
    private var popBuffers: [AVAudioPCMBuffer] = []
    private var popIndex = 0
    /// Number of pops started so far.
    private(set) var popCount = 0
    private let blend: LoopBlend
    private var popTrigger: PopTrigger
    private var wantsToRun = false
    private var isFadingOut = false
    private var observers: [NSObjectProtocol] = []
    private var isInterrupted = false
    /// Called on the main queue when the engine could not be restarted after an interruption or
    /// route change. The synth is fully stopped by then.
    var onRestartFailure: ((Error) -> Void)?

    var isRunning: Bool { wantsToRun && engine.isRunning }

    init(profile: EngineProfile, mode: Mode = .realtime, popProbability: Double = 0.6,
         seed: UInt64 = UInt64.random(in: 0...UInt64.max)) throws {
        self.profile = profile
        self.mode = mode
        blend = LoopBlend(loops: profile.loops)
        popTrigger = PopTrigger(probability: popProbability, seed: seed)
        smoothedRPM = Smoothed(value: profile.idleRPM, timeConstant: Self.rpmTimeConstant)
        smoothedLoad = Smoothed(value: 0, timeConstant: Self.loadTimeConstant)
        smoothedVolume = Smoothed(value: 1, timeConstant: Self.volumeTimeConstant)

        if case let .offline(sampleRate, maxFrames) = mode {
            // Must happen before touching mainMixerNode/outputNode (AVAudioEngine.h).
            let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maxFrames)
        }

        var loopPeaks: [Float] = []
        for loop in profile.loops {
            let buffer = try Self.loadBuffer(profile: profile, file: loop.file)
            let voice = Voice(player: AVAudioPlayerNode(), varispeed: AVAudioUnitVarispeed(),
                              fader: AVAudioMixerNode(), buffer: buffer)
            engine.attach(voice.player)
            engine.attach(voice.varispeed)
            engine.attach(voice.fader)
            engine.connect(voice.player, to: voice.varispeed, format: buffer.format)
            engine.connect(voice.varispeed, to: voice.fader, format: buffer.format)
            engine.connect(voice.fader, to: engine.mainMixerNode, format: buffer.format)
            voice.fader.outputVolume = 0
            voices.append(voice)
            loopPeaks.append(Self.peak(of: buffer))
        }
        popBuffers = try profile.popSamples.map { try Self.loadBuffer(profile: profile, file: $0) }
        // One pop player with one connection format: a differing file would throw in scheduleBuffer.
        if let format = popBuffers.first?.format,
           let odd = zip(profile.popSamples, popBuffers).first(where: { $0.1.format != format }) {
            throw SynthError.unreadableFile(odd.0)
        }
        engine.attach(popPlayer)
        if let format = popBuffers.first?.format {
            engine.connect(popPlayer, to: engine.mainMixerNode, format: format)
        }

        // Worst case of sum(gain_i * peak_i) under the equal-power law: within a layer, adjacent
        // loops a,b give at most sqrt(pa^2 + pb^2); the two layers then combine the same way.
        func layerBound(_ isLoad: Bool) -> Float {
            let peaks = zip(profile.loops, loopPeaks).filter { $0.0.load == isLoad }
                .sorted { $0.0.rpm < $1.0.rpm }.map(\.1)
            guard !peaks.isEmpty else { return 0 }
            let pairs = zip(peaks, peaks.dropFirst()).map { ($0 * $0 + $1 * $1).squareRoot() }
            return max(peaks.max()!, pairs.max() ?? 0)
        }
        let on = layerBound(true), off = layerBound(false)
        let loopBound = (on * on + off * off).squareRoot()
        let popBound = Self.popLevel * (popBuffers.map(Self.peak(of:)).max() ?? 0)
        let worstCase = max(loopBound + popBound, 1e-6) * Self.resamplerMargin
        outputScale = min(1, Self.maxOutputLevel / worstCase)
        engine.mainMixerNode.outputVolume = 0
        applyVoices()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        engine.stop()
    }

    // MARK: Lifecycle

    /// Starts playback, fading in from silence over a few frames of `update`.
    func start() throws {
        if wantsToRun, engine.isRunning {
            // Restarted mid fade-out: keep the current level and fade back up, no reset click.
            isFadingOut = false
            return
        }
        wantsToRun = true
        isFadingOut = false
        smoothedVolume.value = 0
        applyVoices()
        if case .realtime = mode {
            try configureSession()
            installObservers()
        }
        try startEngineAndPlayers()
    }

    /// Fades out over the next `update` calls, then stops (avoids the click of a hard stop).
    /// `isRunning` stays true until the fade has finished.
    func fadeOutAndStop() {
        guard wantsToRun else { return }
        guard engine.isRunning else {
            // Interrupted (call, Siri): nothing is sounding and no `update` will finish a fade.
            // Stop now, or the end of the interruption would bring the sound back.
            stop()
            return
        }
        isFadingOut = true
    }

    /// Stops immediately.
    func stop() {
        wantsToRun = false
        isFadingOut = false
        isInterrupted = false
        voices.forEach { $0.player.stop() }
        popPlayer.stop()
        engine.stop()
        if case .realtime = mode {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func startEngineAndPlayers() throws {
        engine.prepare()
        try engine.start()
        for voice in voices {
            voice.player.stop()
            voice.player.scheduleBuffer(voice.buffer, at: nil, options: .loops)
            voice.player.play()
        }
        if !popBuffers.isEmpty {
            popPlayer.stop()
            popPlayer.play()
        }
    }

    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
    }

    /// Interruptions (calls, Siri), route changes (Bluetooth gone) and engine configuration
    /// changes all stop the engine; restart it if we are supposed to be playing (PRD section 5).
    private func installObservers() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session,
                                            queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            self?.isInterrupted = type == .began
            if type == .ended { self?.restartIfNeeded() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session,
                                            queue: .main) { [weak self] _ in
            self?.restartIfNeeded()
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                            queue: .main) { [weak self] _ in
            self?.restartIfNeeded()
        })
    }

    /// Restarts after an interruption or route change if playback is still wanted.
    func restartIfNeeded() {
        // During a call the route often changes too; a restart then would fail and stop playback
        // for good. Wait for the interruption to end.
        guard wantsToRun, !engine.isRunning, !isInterrupted else { return }
        do {
            if case .realtime = mode { try configureSession() }
            try startEngineAndPlayers()
        } catch {
            stop()
            onRestartFailure?(error)
        }
    }

    /// Halts the engine the way an audio interruption does: playback is still wanted.
    func suspendForInterruption() {
        engine.stop()
    }

    // MARK: Control

    /// Call once per frame with the drivetrain output. Smooths RPM, load and volume over `dt`
    /// (so slider jumps and shifts glide instead of stepping) and pushes rates/gains to the graph.
    func update(rpm: Double, load: Double, dt: Double) {
        let targetRPM = min(max(rpm, profile.idleRPM), profile.redlineRPM)
        _ = smoothedRPM.step(toward: targetRPM, dt: dt)
        _ = smoothedLoad.step(toward: min(max(load, 0), 1), dt: dt)
        _ = smoothedVolume.step(toward: isFadingOut ? 0 : volume, dt: dt)
        applyVoices()
        if isFadingOut, smoothedVolume.value < 0.002 {
            stop()
            return
        }

        let fraction = (targetRPM - profile.idleRPM) / (profile.redlineRPM - profile.idleRPM)
        for gain in popTrigger.update(load: load, rpmFraction: fraction, dt: dt) where !popBuffers.isEmpty {
            firePop(gain: Float(gain))
        }
    }

    /// Current per-loop gain and rate (for inspection/tests).
    var currentVoices: [LoopBlend.Voice] {
        blend.voices(rpm: smoothedRPM.value, load: smoothedLoad.value)
    }

    private func applyVoices() {
        for (voice, setting) in zip(voices, currentVoices) {
            voice.varispeed.rate = Float(setting.rate)
            voice.fader.outputVolume = Float(setting.gain)
        }
        engine.mainMixerNode.outputVolume = outputScale * Float(smoothedVolume.value)
    }

    private func firePop(gain: Float) {
        guard engine.isRunning else { return }
        let buffer = popBuffers[popIndex % popBuffers.count]
        popIndex += 1
        popCount += 1
        // One pop player: queued pops play back to back, never overlapping (keeps the level bound).
        popPlayer.volume = min(max(gain, 0), 1) * Self.popLevel
        popPlayer.scheduleBuffer(buffer, at: nil, options: [])
    }

    // MARK: Offline rendering

    /// Renders `frameCount` frames (<= maximumFrameCount) in offline mode.
    func render(frameCount: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
        guard case .offline = mode else { throw SynthError.notOffline }
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: frameCount)!
        let status = try engine.renderOffline(frameCount, to: buffer)
        guard status == .success else { throw SynthError.renderFailed("status \(status.rawValue)") }
        return buffer
    }

    // MARK: Helpers

    private static func loadBuffer(profile: EngineProfile, file: String) throws -> AVAudioPCMBuffer {
        guard let url = profile.url(for: file), FileManager.default.fileExists(atPath: url.path) else {
            throw SynthError.missingFile(file)
        }
        let audioFile = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFile.processingFormat,
                                            frameCapacity: AVAudioFrameCount(audioFile.length)) else {
            throw SynthError.unreadableFile(file)
        }
        try audioFile.read(into: buffer)
        return buffer
    }

    private static func peak(of buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData else { return 1 }
        var peak: Float = 0
        for channel in 0..<Int(buffer.format.channelCount) {
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[channel][i])) }
        }
        return peak
    }
}
