import SwiftUI

/// Big speed digits with the KM/H unit. In REV mode the car is parked, so the readout dims
/// and carries a PARKED tag instead of pretending to move.
struct SpeedReadout: View {
    var speedKmh: Double
    var isParked: Bool

    /// Scales with Dynamic Type, capped so it never pushes the layout apart.
    @ScaledMetric(relativeTo: .largeTitle) private var digitSize: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.s) {
                Text("SPEED").telemetryLabel()
                if isParked {
                    Text("PARKED")
                        .font(Typography.label).tracking(1.2)
                        .foregroundStyle(Theme.ice)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().strokeBorder(Theme.ice.opacity(0.5), lineWidth: 1))
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: Spacing.s) {
                Text(String(format: "%03d", Int(speedKmh.rounded())))
                    .font(Typography.numeral(min(digitSize, 84)))
                    .foregroundStyle(isParked ? Theme.textTertiary : Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("KM/H").telemetryLabel()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("속도")
        .accessibilityValue(isParked ? "정차 중, 시속 0킬로미터" : "시속 \(Int(speedKmh.rounded()))킬로미터")
        .accessibilityAddTraits(.updatesFrequently)
    }
}
