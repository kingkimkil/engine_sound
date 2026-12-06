import Foundation

/// One engine: a JSON file plus the audio files it names (PRD section 4, "엔진 프로필 데이터").
///
/// JSON shape (see `Resources/Engines/v8/v8.json`):
/// ```json
/// { "id": "v8", "name": "V8", "cylinders": 8, "idleRPM": 800, "redlineRPM": 7000,
///   "gearRatios": [3.8, 2.3, 1.6, 1.2, 1.0, 0.82], "finalDrive": 3.4,
///   "shiftUpRPM": { "low": 2500, "high": 6500 }, "shiftDownRPM": 1300,
///   "tireRadius": 0.33,
///   "loops": [ { "rpm": 800, "load": true, "file": "v8_800_on.caf" }, ... ],
///   "popSamples": ["pop1.caf", "pop2.caf"] }
/// ```
/// `shiftUpRPM` also accepts a single number (same threshold at every throttle).
/// `tireRadius` is optional and defaults to `EngineProfile.defaultTireRadius`.
struct EngineProfile: Codable, Equatable, Identifiable {
    struct Loop: Codable, Equatable {
        /// RPM the loop was recorded at; playback rate = target RPM / this value.
        var rpm: Double
        /// `true` = under load (on-throttle layer), `false` = overrun (off-throttle layer).
        var load: Bool
        /// File name relative to the profile's directory, `{engineId}_{rpm}_{on|off}.caf`.
        var file: String
    }

    /// Throttle-dependent upshift point: `low` at throttle 0, `high` at throttle 1, linear between.
    struct ShiftUpRPM: Codable, Equatable {
        var low: Double
        var high: Double

        func at(throttle: Double) -> Double {
            low + (high - low) * min(max(throttle, 0), 1)
        }

        init(low: Double, high: Double) {
            self.low = low
            self.high = high
        }

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer().decode(Double.self) {
                self.init(low: single, high: single)
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(low: try c.decode(Double.self, forKey: .low), high: try c.decode(Double.self, forKey: .high))
        }

        private enum CodingKeys: String, CodingKey { case low, high }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(low, forKey: .low)
            try c.encode(high, forKey: .high)
        }
    }

    static let defaultTireRadius = 0.33

    var id: String
    var name: String
    var cylinders: Int
    var idleRPM: Double
    var redlineRPM: Double
    var gearRatios: [Double]
    var finalDrive: Double
    var shiftUpRPM: ShiftUpRPM
    var shiftDownRPM: Double
    var tireRadius: Double
    var loops: [Loop]
    var popSamples: [String]

    /// Directory holding the profile's audio files. Set by the loader; not part of the JSON.
    var directory: URL?

    private enum CodingKeys: String, CodingKey {
        case id, name, cylinders, idleRPM, redlineRPM, gearRatios, finalDrive
        case shiftUpRPM, shiftDownRPM, tireRadius, loops, popSamples
    }

    init(id: String, name: String, cylinders: Int, idleRPM: Double, redlineRPM: Double,
         gearRatios: [Double], finalDrive: Double, shiftUpRPM: ShiftUpRPM, shiftDownRPM: Double,
         tireRadius: Double = EngineProfile.defaultTireRadius, loops: [Loop], popSamples: [String],
         directory: URL? = nil) {
        self.id = id
        self.name = name
        self.cylinders = cylinders
        self.idleRPM = idleRPM
        self.redlineRPM = redlineRPM
        self.gearRatios = gearRatios
        self.finalDrive = finalDrive
        self.shiftUpRPM = shiftUpRPM
        self.shiftDownRPM = shiftDownRPM
        self.tireRadius = tireRadius
        self.loops = loops
        self.popSamples = popSamples
        self.directory = directory
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        cylinders = try c.decode(Int.self, forKey: .cylinders)
        idleRPM = try c.decode(Double.self, forKey: .idleRPM)
        redlineRPM = try c.decode(Double.self, forKey: .redlineRPM)
        gearRatios = try c.decode([Double].self, forKey: .gearRatios)
        finalDrive = try c.decode(Double.self, forKey: .finalDrive)
        shiftUpRPM = try c.decode(ShiftUpRPM.self, forKey: .shiftUpRPM)
        shiftDownRPM = try c.decode(Double.self, forKey: .shiftDownRPM)
        tireRadius = try c.decodeIfPresent(Double.self, forKey: .tireRadius) ?? Self.defaultTireRadius
        loops = try c.decode([Loop].self, forKey: .loops)
        popSamples = try c.decodeIfPresent([String].self, forKey: .popSamples) ?? []
        directory = nil
    }

    func url(for file: String) -> URL? {
        directory?.appendingPathComponent(file)
    }
}

enum EngineProfileError: Error, Equatable, CustomStringConvertible {
    case enginesFolderMissing
    case invalid(profile: String, reason: String)

    var description: String {
        switch self {
        case .enginesFolderMissing: return "Engines/ folder not found in bundle"
        case let .invalid(profile, reason): return "Engine profile \(profile) invalid: \(reason)"
        }
    }
}

enum EngineProfileLoader {
    static let folderName = "Engines"

    /// Loads every `*.json` found (recursively) under the bundle's `Engines/` folder.
    /// Each profile's audio files are resolved relative to the JSON's own directory.
    static func loadAll(bundle: Bundle = .main) throws -> [EngineProfile] {
        guard let root = bundle.resourceURL?.appendingPathComponent(folderName, isDirectory: true),
              FileManager.default.fileExists(atPath: root.path) else {
            throw EngineProfileError.enginesFolderMissing
        }
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension.lowercased() == "json" } ?? []
        return try files
            .sorted { $0.path < $1.path }
            .map { try load(from: $0) }
    }

    static func load(from jsonURL: URL) throws -> EngineProfile {
        var profile = try JSONDecoder().decode(EngineProfile.self, from: Data(contentsOf: jsonURL))
        profile.directory = jsonURL.deletingLastPathComponent()
        try validate(profile)
        return profile
    }

    /// Checks the invariants the drivetrain and synth rely on.
    static func validate(_ p: EngineProfile) throws {
        func fail(_ reason: String) -> EngineProfileError { .invalid(profile: p.id, reason: reason) }
        guard p.cylinders > 0 else { throw fail("cylinders must be > 0") }
        guard p.idleRPM > 0, p.idleRPM < p.redlineRPM else { throw fail("need 0 < idleRPM < redlineRPM") }
        guard !p.gearRatios.isEmpty, p.gearRatios.allSatisfy({ $0 > 0 }), p.finalDrive > 0 else {
            throw fail("gear ratios and final drive must be positive")
        }
        guard zip(p.gearRatios, p.gearRatios.dropFirst()).allSatisfy({ $0 > $1 }) else {
            throw fail("gearRatios must be strictly decreasing")
        }
        guard p.shiftUpRPM.low <= p.shiftUpRPM.high, p.shiftUpRPM.high <= p.redlineRPM,
              p.shiftDownRPM < p.shiftUpRPM.low else {
            throw fail("need shiftDownRPM < shiftUpRPM.low <= shiftUpRPM.high <= redlineRPM")
        }
        guard p.tireRadius > 0 else { throw fail("tireRadius must be > 0") }
        guard !p.loops.isEmpty else { throw fail("no loops") }
        for load in [true, false] {
            let rpms = p.loops.filter { $0.load == load }.map(\.rpm)
            guard zip(rpms, rpms.dropFirst()).allSatisfy({ $0 < $1 }) else {
                throw fail("\(load ? "on" : "off") loops must be sorted by strictly increasing rpm")
            }
        }
        guard p.loops.allSatisfy({ $0.rpm > 0 }) else { throw fail("loop rpm must be > 0") }
        for file in p.loops.map(\.file) + p.popSamples {
            guard let url = p.url(for: file), FileManager.default.fileExists(atPath: url.path) else {
                throw fail("missing audio file \(file)")
            }
        }
    }
}
