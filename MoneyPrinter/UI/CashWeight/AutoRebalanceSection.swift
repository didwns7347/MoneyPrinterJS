import SwiftUI

/// 단축어 자동 리밸런싱의 스위치와 마지막 실행 결과입니다.
struct AutoRebalanceSection: View {
    @AppStorage(AutoRebalance.Keys.liveOrders) private var liveOrders = false
    @AppStorage(AutoRebalance.Keys.maxBuyAmount) private var maxBuyAmount = AutoRebalance.defaultMaxBuyAmount
    @AppStorage(AutoRebalance.Keys.lastRunAt) private var lastRunAt: Double = 0
    @AppStorage(AutoRebalance.Keys.lastRunMessage) private var lastRunMessage = ""
    @State private var confirmingLive = false
    @State private var isRunning = false

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { liveOrders },
                set: { newValue in
                    if newValue { confirmingLive = true } else { liveOrders = false }
                }
            )) {
                Text("실제 주문 보내기")
            }
            .tint(Theme.accent)
            Stepper(value: $maxBuyAmount, in: 500_000 ... 50_000_000, step: 500_000) {
                LabeledContent("1회 매수 상한", value: DisplayNumber.won(String(maxBuyAmount)))
                    .monospacedDigit()
            }
            if !lastRunMessage.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lastRunText)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                    Text(lastRunMessage)
                        .font(.subheadline)
                }
            }
            Button {
                Task {
                    isRunning = true
                    await AutoRebalance.run()
                    isRunning = false
                }
            } label: {
                Label(isRunning ? "실행 중" : (liveOrders ? "지금 한 번 실행 (주문 포함)" : "지금 한 번 실행"), systemImage: "play.circle")
            }
            .disabled(isRunning)
        } header: {
            Label("자동 리밸런싱", systemImage: "clock.arrow.2.circlepath")
                .font(.subheadline.weight(.semibold))
        } footer: {
            Text("단축어 앱 → 자동화 → 특정 시간(예: 평일 15:00) → 즉시 실행 → \"리밸런싱 실행\"을 추가하세요. 실제 주문이 꺼져 있으면 보냈을 주문만 알림으로 알려 줍니다. 주문은 하루 한 번까지이고, 매도는 상한 없이 냅니다.")
        }
        .listRowBackground(Theme.card)
        .task { await RebalanceNotifier.requestAuthorization() }
        .alert(liveAlertTitle, isPresented: $confirmingLive) {
            Button("켜기", role: .destructive) { liveOrders = true }
            Button("취소", role: .cancel) {}
        } message: {
            Text("단축어가 실행될 때 확인 없이 시장가 주문을 보냅니다.")
        }
    }

    private var liveAlertTitle: String {
        APIConfigManager.isDemo ? "모의투자 자동 주문을 켤까요?" : "실전 자동 주문을 켤까요?"
    }

    private var lastRunText: String {
        let date = Date(timeIntervalSinceReferenceDate: lastRunAt)
        return "마지막 실행 " + date.formatted(date: .abbreviated, time: .shortened)
    }
}
