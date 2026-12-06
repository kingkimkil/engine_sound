import SwiftUI

/// Current engine: name big and italic, cylinder count and redline beside it.
struct EngineBadge: View {
    var name: String
    var cylinders: Int
    var idleRPM: Double
    var redlineRPM: Double

    var body: some View {
        HStack(spacing: Spacing.m) {
            // Heat bar on the leading edge
            SlantedRectangle(slant: 4, cornerRadius: 1)
                .fill(LinearGradient(colors: [Theme.ember, Theme.redline], startPoint: .top, endPoint: .bottom))
                .frame(width: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text("ENGINE").telemetryLabel()
                    .fixedSize()
                HStack(alignment: .center, spacing: Spacing.m) {
                    Text(name)
                        .font(Typography.title)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .layoutPriority(1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(cylinders) CYL")
                            .foregroundStyle(Theme.textSecondary)
                        Text("\(Int(redlineRPM).formatted(.number.grouping(.never))) RPM")
                            .foregroundStyle(Theme.redline)
                    }
                    .font(.system(.caption, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Spacing.s)
        .padding(.leading, Spacing.m + Geometry.slant * 0.5)
        .padding(.trailing, Spacing.s + Geometry.slant)
        .frame(maxHeight: .infinity)
        .slantedPanel()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("현재 엔진")
        .accessibilityValue("\(name), \(cylinders)기통, 최고 \(Int(redlineRPM)) RPM")
    }
}
