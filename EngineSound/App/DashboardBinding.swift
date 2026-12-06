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
    /// What the dashboard shows for the controller's current state. A stopped engine reads 0 rpm.
    @MainActor
    init(_ controller: EngineController) {
        self.init(engineName: controller.profile.name,
                  cylinders: controller.profile.cylinders,
                  rpm: controller.isPlaying ? controller.rpm : 0,
                  idleRPM: controller.profile.idleRPM,
                  redlineRPM: controller.profile.redlineRPM,
                  gear: controller.gear,
                  speedKmh: controller.speedKmh,
                  isPlaying: controller.isPlaying)
    }
}
