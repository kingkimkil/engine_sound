import SwiftUI

@main
struct EngineSoundApp: App {
    @State private var controller: EngineController?
    @State private var loadError: String?

    init() {
        do {
            let controller = try EngineController.makeDefault()
            #if DEBUG
            Self.applyDemoArguments(to: controller)
            #endif
            _controller = State(initialValue: controller)
        } catch {
            _loadError = State(initialValue: String(describing: error))
        }
    }

    var body: some Scene {
        WindowGroup {
            if let controller {
                RootView(controller: controller)
            } else {
                Text(loadError ?? "엔진을 불러오지 못했습니다.")
                    .padding()
                    .preferredColorScheme(.dark)
            }
        }
    }

    #if DEBUG
    /// Launch arguments for screenshots and manual QA, e.g.
    /// `-demoAutoplay YES -demoThrottle 0.8 -demoMode drive -demoMuted YES`.
    private static func applyDemoArguments(to controller: EngineController) {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "demoMuted") { controller.volume = 0 }
        if defaults.string(forKey: "demoMode") == "drive" { controller.mode = .simulatedDrive }
        controller.throttle = defaults.double(forKey: "demoThrottle")
        if defaults.bool(forKey: "demoAutoplay") { controller.start() }
    }
    #endif
}
