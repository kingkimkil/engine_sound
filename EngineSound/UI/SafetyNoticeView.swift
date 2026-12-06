import SwiftUI

/// First-launch driving-safety notice (PRD §7 음량 보호, §9 주행 안전).
/// Persisting "already seen" is the caller's job; this view only reports confirmation.
struct SafetyNoticeView: View {
    var onConfirm: () -> Void

    init(onConfirm: @escaping () -> Void) {
        self.onConfirm = onConfirm
    }

    @State private var confirmed = false

    private struct Item: Identifiable {
        let id = UUID()
        let symbol: String
        let title: String
        let body: String
    }

    private let items: [Item] = [
        Item(symbol: "ear.trianglebadge.exclamationmark",
             title: "바깥 소리를 가릴 수 있어요",
             body: "엔진 소리가 경적이나 구급차·소방차 사이렌 같은 주변 소리를 덮을 수 있습니다. 바깥 소리가 들리는 음량으로 사용하세요."),
        Item(symbol: "hifispeaker.2.fill",
             title: "차량 실내 스피커 전용",
             body: "블루투스, CarPlay, AUX로 연결한 차량 스피커로 실내에서 듣는 것을 전제로 합니다. 차 밖으로 소리를 내보내지 마세요."),
        Item(symbol: "parkingsign.circle.fill",
             title: "조작은 정차 중에만",
             body: "엔진 변경과 스로틀 테스트는 차가 완전히 멈춘 상태에서 하세요. 주행 중에는 화면을 보거나 조작하지 마세요."),
        Item(symbol: "speaker.wave.2.fill",
             title: "낮은 음량부터 시작하세요",
             body: "엔진 소리의 최대 음량에는 상한이 있습니다. 처음에는 낮은 음량으로 시작해 조금씩 올리세요."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    header
                    VStack(spacing: Spacing.s) {
                        ForEach(items) { row($0) }
                    }
                }
                .padding(.horizontal, Spacing.gutter)
                .padding(.top, Spacing.xl)
                .padding(.bottom, Spacing.l)
            }
            .scrollBounceBehavior(.basedOnSize)

            confirmBar
        }
        .background(CarbonBackground())
        .preferredColorScheme(.dark)
        .sensoryFeedback(Haptics.confirm, trigger: confirmed)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                SlantedRectangle(slant: 4, cornerRadius: 1)
                    .fill(Theme.heatGradient)
                    .frame(width: 26, height: 6)
                Text("SAFETY FIRST").telemetryLabel(Theme.ember)
            }
            .accessibilityHidden(true)
            Text("운전 전에\n꼭 확인하세요")
                .font(.system(.largeTitle, weight: .black))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("이 앱은 차량 스피커로 엔진 소리를 들려줍니다. 안전하게 쓰기 위해 아래 내용을 꼭 지켜 주세요.")
                .font(Typography.body)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ item: Item) -> some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Image(systemName: item.symbol)
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(Theme.ember)
                .frame(width: 36, height: 36)
                .background(SlantedRectangle(slant: 5, cornerRadius: 3).fill(Theme.ember.opacity(0.12)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(item.title)
                    .font(Typography.bodyEmphasis)
                    .foregroundStyle(Theme.textPrimary)
                Text(item.body)
                    .font(.system(.subheadline))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Spacing.l)
        .background(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).fill(Theme.carbon1))
        .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var confirmBar: some View {
        Button {
            confirmed = true
            onConfirm()
        } label: {
            Text("확인했습니다")
                .font(.system(.headline, weight: .heavy))
                .foregroundStyle(Theme.highlight)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(SlantedRectangle(slant: 12, cornerRadius: 4).fill(Theme.ignitionGradient))
                .glow(Theme.redline, radius: 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .accessibilityHint("안전 안내를 닫고 대시보드로 이동합니다")
        .padding(.horizontal, Spacing.gutter)
        .padding(.top, Spacing.m)
        .padding(.bottom, Spacing.s)
        .background(
            LinearGradient(colors: [Theme.carbon0.opacity(0), Theme.carbon0], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
    }
}
