import SwiftUI

/// Two-position REV / DRIVE switch made of slanted segments. The selection slides between them.
struct ModeSwitch: View {
    @Binding var mode: DriveMode

    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(DriveMode.allCases) { m in
                let selected = m == mode
                Button {
                    guard m != mode else { return }
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { mode = m }
                } label: {
                    VStack(spacing: 1) {
                        Text(m.shortLabel)
                            .font(Typography.button)
                            .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
                        Text(m.detailLabel)
                            .font(.system(.caption2, weight: .semibold).width(.expanded))
                            .tracking(0.8)
                            .foregroundStyle(selected ? accent(m) : Theme.textTertiary)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, Spacing.s)
                    .frame(maxWidth: .infinity, minHeight: Geometry.minTouch)
                    .background {
                        if selected {
                            SlantedRectangle(slant: Geometry.slant * 0.8)
                                .fill(Theme.carbon2)
                                .overlay(alignment: .bottom) {
                                    SlantedRectangle(slant: 2, cornerRadius: 0)
                                        .fill(accent(m))
                                        .frame(height: 3)
                                        .padding(.horizontal, Geometry.slant)
                                        .glow(accent(m), radius: 6)
                                }
                                .overlay(SlantedRectangle(slant: Geometry.slant * 0.8).strokeBorder(Theme.hairlineStrong, lineWidth: 1))
                                .matchedGeometryEffect(id: "sel", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.spokenLabel)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .slantedPanel()
        .sensoryFeedback(Haptics.modeChange, trigger: mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("모드")
    }

    private func accent(_ m: DriveMode) -> Color {
        m == .neutralRev ? Theme.redline : Theme.ice
    }
}
