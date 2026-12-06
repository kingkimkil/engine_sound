import Foundation

/// How the throttle is interpreted.
enum DriveMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    /// Parked, gearbox in neutral: the throttle revs the engine directly (F-02).
    case neutralRev
    /// The throttle drives a simulated car: speed and gears follow (desk test of F-04/F-05).
    case simulatedDrive

    var id: String { rawValue }

    /// Short telemetry label shown on the switch.
    var shortLabel: String {
        switch self {
        case .neutralRev: "REV"
        case .simulatedDrive: "DRIVE"
        }
    }

    /// Secondary line on the switch.
    var detailLabel: String {
        switch self {
        case .neutralRev: "N · PARKED"
        case .simulatedDrive: "SIMULATED"
        }
    }

    /// VoiceOver name.
    var spokenLabel: String {
        switch self {
        case .neutralRev: "정차 공회전 모드"
        case .simulatedDrive: "주행 시뮬레이션 모드"
        }
    }
}

/// A plain-value snapshot of everything the dashboard shows. The integration layer builds one
/// per frame from the engine controller; the views never touch the audio core.
struct DashboardSnapshot: Equatable, Sendable {
    /// Engine display name, e.g. "V8". Engine-type names only, never brands or models.
    var engineName: String
    var cylinders: Int
    var rpm: Double
    var idleRPM: Double
    var redlineRPM: Double
    /// Current gear; 0 = neutral.
    var gear: Int
    var speedKmh: Double
    var isPlaying: Bool

    init(engineName: String, cylinders: Int, rpm: Double, idleRPM: Double, redlineRPM: Double,
         gear: Int, speedKmh: Double, isPlaying: Bool) {
        self.engineName = engineName
        self.cylinders = cylinders
        self.rpm = rpm
        self.idleRPM = idleRPM
        self.redlineRPM = redlineRPM
        self.gear = gear
        self.speedKmh = speedKmh
        self.isPlaying = isPlaying
    }

    /// Top of the gauge scale: redline plus at least 500 rpm of red zone, rounded up to 1000.
    var gaugeMaxRPM: Double {
        max(1000, ((redlineRPM + 500) / 1000).rounded(.up) * 1000)
    }

    var isAtRedline: Bool { rpm >= redlineRPM - 1 }

    /// "N" or the gear number.
    var gearLabel: String { gear <= 0 ? "N" : "\(gear)" }

    static let preview = DashboardSnapshot(
        engineName: "V8", cylinders: 8, rpm: 850, idleRPM: 850, redlineRPM: 7000,
        gear: 0, speedKmh: 0, isPlaying: false
    )
}
