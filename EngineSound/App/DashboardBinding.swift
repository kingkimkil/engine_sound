import SwiftUI

// Glue between the audio core and the value-driven dashboard views.

extension DriveMode {
    init(_ mode: EngineController.Mode) {
        switch mode {
        case .neutralRev: self = .neutralRev
        case .simulatedDrive: self = .simulatedDrive
        }
    }

    var controllerMode: EngineController.Mode {
        switch self {
        case .neutralRev: .neutralRev
        case .simulatedDrive: .simulatedDrive
        }
    }
}

extension DashboardSnapshot {
    /// What the dashboard shows for the controller's current state. A stopped engine reads
    /// 0 rpm, neutral and 0 km/h, including while the sound is still fading out.
    @MainActor
    init(_ controller: EngineController) {
        self.init(engineName: controller.profile.name,
                  cylinders: controller.profile.cylinders,
                  rpm: controller.isPlaying ? controller.rpm : 0,
                  idleRPM: controller.profile.idleRPM,
                  redlineRPM: controller.profile.redlineRPM,
                  gear: controller.isPlaying ? controller.gear : 0,
                  speedKmh: controller.isPlaying ? controller.speedKmh : 0,
                  isPlaying: controller.isPlaying)
    }
}
