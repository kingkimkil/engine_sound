import SwiftUI

/// App flow: animated splash, then the dashboard. The driving-safety notice covers the dashboard
/// on first launch until it is confirmed.
struct RootView: View {
    @Bindable var controller: EngineController

    @AppStorage("hasSeenSafetyNotice") private var hasSeenSafetyNotice = false
    @State private var showsSplash = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            DashboardView(
                snapshot: DashboardSnapshot(controller),
                throttle: $controller.throttle,
                mode: Binding(get: { DriveMode(controller.mode) },
                              set: { controller.mode = $0.controllerMode }),
                onTogglePlay: controller.toggle
            )
            .fullScreenCover(isPresented: noticeIsPresented) {
                SafetyNoticeView { hasSeenSafetyNotice = true }
                    .interactiveDismissDisabled()
            }

            if showsSplash {
                SplashView {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { showsSplash = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var noticeIsPresented: Binding<Bool> {
        Binding(get: { !showsSplash && !hasSeenSafetyNotice }, set: { _ in })
    }
}
