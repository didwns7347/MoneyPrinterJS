import Foundation
import Testing
@testable import MoneyPrinter

@MainActor
struct AutoRebalanceTests {
    private let today = "2026-12-11"

    private func plan(_ action: RebalanceOrder.Action, price: Int = 10_000) -> RebalanceOrder {
        RebalanceOrder(action: action, price: price, held: 0, cash: 0, targetQuantity: 0)
    }

    private func settings(live: Bool = true, maxBuy: Int = 3_000_000, lastOrderDay: String? = nil) -> AutoRebalance.Settings {
        AutoRebalance.Settings(liveOrders: live, maxBuyAmount: maxBuy, lastOrderDay: lastOrderDay)
    }

    @Test func notifyModeNeverSends() {
        let decision = AutoRebalance.decide(plan: plan(.buy(10)), settings: settings(live: false), today: today)
        #expect(decision == .skip("알림 모드라 주문하지 않았습니다. 실제 주문이었다면 10주 매수"))
    }

    @Test func sendsWhenLive() {
        #expect(AutoRebalance.decide(plan: plan(.buy(10)), settings: settings(), today: today) == .send(.buy, 10))
        #expect(AutoRebalance.decide(plan: plan(.sell(5)), settings: settings(), today: today) == .send(.sell, 5))
    }

    @Test func holdSkips() {
        let decision = AutoRebalance.decide(plan: plan(.hold("목표와 같습니다.")), settings: settings(), today: today)
        #expect(decision == .skip("주문 없음: 목표와 같습니다."))
    }

    @Test func onlyOneOrderPerDay() {
        let decision = AutoRebalance.decide(plan: plan(.sell(5)), settings: settings(lastOrderDay: today), today: today)
        #expect(decision == .skip("오늘 이미 주문했습니다. 5주 매도는 보내지 않았습니다."))
        #expect(AutoRebalance.decide(plan: plan(.sell(5)), settings: settings(lastOrderDay: "2026-12-10"), today: today) == .send(.sell, 5))
    }

    @Test func capsBuysButNotSells() {
        let capped = settings(maxBuy: 1_000_000)
        #expect(AutoRebalance.decide(plan: plan(.buy(100)), settings: capped, today: today) == .send(.buy, 100))
        if case .skip = AutoRebalance.decide(plan: plan(.buy(101)), settings: capped, today: today) {} else {
            Issue.record("상한을 넘는 매수는 보내지 않아야 합니다.")
        }
        #expect(AutoRebalance.decide(plan: plan(.sell(500)), settings: capped, today: today) == .send(.sell, 500))
    }

    @Test func settingsDefaultToNotifyMode() throws {
        let defaults = try #require(UserDefaults(suiteName: "AutoRebalanceTests"))
        defaults.removePersistentDomain(forName: "AutoRebalanceTests")
        let loaded = AutoRebalance.Settings.load(defaults)
        #expect(!loaded.liveOrders)
        #expect(loaded.maxBuyAmount == AutoRebalance.defaultMaxBuyAmount)
        #expect(loaded.lastOrderDay == nil)
    }
}
