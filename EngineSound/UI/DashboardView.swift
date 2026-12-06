import SwiftUI

/// The main screen (F-01, F-02): current engine, mode switch, shift lights, tach with gear and
/// live RPM, speed, ignition, and the throttle. Fits one iPhone screen without scrolling at the
/// default text size; at large Dynamic Type sizes it scrolls instead of clipping.
///
/// Driven entirely by values: the integration layer passes a fresh `snapshot` each frame and
/// owns `throttle` and `mode`.
struct DashboardView: View {
    var snapshot: DashboardSnapshot
    @Binding var throttle: Double
    @Binding var mode: DriveMode
    var onTogglePlay: () -> Void

    init(snapshot: DashboardSnapshot,
         throttle: Binding<Double>,
         mode: Binding<DriveMode>,
         onTogglePlay: @escaping () -> Void) {
        self.snapshot = snapshot
        self._throttle = throttle
        self._mode = mode
        self.onTogglePlay = onTogglePlay
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geo in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    header
                    Spacer(minLength: Spacing.m)
                    engineRow
                    Spacer(minLength: Spacing.m)
                    ShiftLights(rpm: snapshot.rpm, redlineRPM: snapshot.redlineRPM)
                        .padding(.horizontal, Spacing.xl)
                        .opacity(snapshot.isPlaying ? 1 : 0.5)
                    Spacer(minLength: Spacing.s)
                    TachometerGauge(
                        rpm: snapshot.rpm,
                        idleRPM: snapshot.idleRPM,
                        redlineRPM: snapshot.redlineRPM,
                        maxRPM: snapshot.gaugeMaxRPM,
                        gear: snapshot.gear,
                        isActive: snapshot.isPlaying
                    )
                    .frame(maxWidth: 440)
                    Spacer(minLength: Spacing.s)
                    controlRow
                    Spacer(minLength: Spacing.l)
                    ThrottleControl(value: $throttle,
                                    restHint: mode == .neutralRev ? "PUSH TO REV" : "PUSH TO DRIVE")
                }
                .padding(.horizontal, Spacing.gutter)
                .padding(.top, Spacing.s)
                .padding(.bottom, Spacing.m)
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .background(CarbonBackground())
        // An instrument cluster: text still scales a long way, but stops before the readouts
        // would have to be split across screens.
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .preferredColorScheme(.dark)
        .sensoryFeedback(Haptics.limiter, trigger: snapshot.isAtRedline) { old, new in new && !old }
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .center) {
            Wordmark(size: 22)
                .fixedSize()
            Spacer(minLength: Spacing.s)
            StatusPill(isLive: snapshot.isPlaying)
        }
        .frame(minHeight: 32)
    }

    @ViewBuilder
    private var engineRow: some View {
        let badge = EngineBadge(name: snapshot.engineName, cylinders: snapshot.cylinders,
                                idleRPM: snapshot.idleRPM, redlineRPM: snapshot.redlineRPM)
        if typeSize >= .xxLarge {
            VStack(spacing: Spacing.s) {
                badge
                ModeSwitch(mode: $mode)
            }
        } else {
            HStack(spacing: Spacing.s) {
                badge
                ModeSwitch(mode: $mode)
                    .frame(maxWidth: 172)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var controlRow: some View {
        let speed = SpeedReadout(speedKmh: snapshot.speedKmh, isParked: mode == .neutralRev)
            .frame(maxWidth: .infinity, alignment: .leading)
        let ignition = IgnitionButton(isRunning: snapshot.isPlaying, action: onTogglePlay)
        if typeSize.isAccessibilitySize {
            VStack(spacing: Spacing.l) { speed; ignition }
        } else {
            HStack(alignment: .center, spacing: Spacing.m) { speed; ignition }
        }
    }
}

/// LIVE / STANDBY indicator in the header.
struct StatusPill: View {
    var isLive: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isLive ? Theme.redline : Theme.textTertiary)
                .frame(width: 7, height: 7)
                .glow(Theme.redline, radius: 6, isOn: isLive)
            Text(isLive ? "LIVE" : "STANDBY")
                .font(Typography.label).tracking(Typography.labelTracking)
                .foregroundStyle(isLive ? Theme.textPrimary : Theme.textSecondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Theme.carbon1))
        .overlay(Capsule().strokeBorder(isLive ? Theme.redline.opacity(0.5) : Theme.hairline, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("엔진 소리")
        .accessibilityValue(isLive ? "재생 중" : "대기 중")
    }
}
