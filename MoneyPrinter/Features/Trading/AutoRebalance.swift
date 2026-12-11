import Foundation

/// 단축어 자동화가 정해진 시각에 부르는 무인 리밸런싱입니다.
/// 기본은 알림 모드라 주문을 보내지 않고, 오늘 보냈을 주문만 알려 줍니다.
enum AutoRebalance {
    static let market = CashWeightMarket.kodexSP500

    enum Keys {
        static let liveOrders = "autoRebalance.liveOrders"
        static let maxBuyAmount = "autoRebalance.maxBuyAmount"
        static let lastOrderDay = "autoRebalance.lastOrderDay"
        static let lastRunAt = "autoRebalance.lastRunAt"
        static let lastRunMessage = "autoRebalance.lastRunMessage"
    }

    /// 1회 매수 금액 상한의 기본값(원).
    static let defaultMaxBuyAmount = 3_000_000

    struct Settings: Equatable {
        /// 꺼져 있으면 주문하지 않고 알림만 보냅니다.
        var liveOrders: Bool
        /// 매수 한 번에 쓸 수 있는 최대 금액. 매도는 현금을 늘리는 방향이라 제한하지 않습니다.
        var maxBuyAmount: Int
        /// 마지막으로 주문을 보낸 서울 날짜. 하루 한 번만 주문합니다.
        var lastOrderDay: String?

        static func load(_ defaults: UserDefaults = .standard) -> Settings {
            let amount = defaults.integer(forKey: Keys.maxBuyAmount)
            return Settings(
                liveOrders: defaults.bool(forKey: Keys.liveOrders),
                maxBuyAmount: amount > 0 ? amount : defaultMaxBuyAmount,
                lastOrderDay: defaults.string(forKey: Keys.lastOrderDay)
            )
        }
    }

    enum Decision: Equatable {
        case skip(String)
        case send(DomesticOrderSide, Int)
    }

    /// 주문 계획과 안전장치로 보낼지 정합니다. 네트워크를 쓰지 않습니다.
    static func decide(plan: RebalanceOrder, settings: Settings, today: String) -> Decision {
        let side: DomesticOrderSide
        let quantity: Int
        switch plan.action {
        case .hold(let reason):
            return .skip("주문 없음: \(reason)")
        case .buy(let count):
            side = .buy
            quantity = count
        case .sell(let count):
            side = .sell
            quantity = count
        }
        guard settings.liveOrders else {
            return .skip("알림 모드라 주문하지 않았습니다. 실제 주문이었다면 \(plan.summary)")
        }
        guard settings.lastOrderDay != today else {
            return .skip("오늘 이미 주문했습니다. \(plan.summary)는 보내지 않았습니다.")
        }
        if side == .buy, quantity * plan.price > settings.maxBuyAmount {
            return .skip("매수 금액 \(won(quantity * plan.price))이 상한 \(won(settings.maxBuyAmount))을 넘어 주문하지 않았습니다.")
        }
        return .send(side, quantity)
    }

    /// 오늘 판단 → 잔고 비교 → 안전장치 → 주문 순서로 한 번 실행하고, 결과를 알림으로 보냅니다.
    @discardableResult
    static func run(now: Date = Date(), defaults: UserDefaults = .standard) async -> String {
        let message: String
        do {
            message = try await perform(now: now, defaults: defaults)
        } catch {
            message = "실패: \(error.localizedDescription)"
        }
        defaults.set(now.timeIntervalSinceReferenceDate, forKey: Keys.lastRunAt)
        defaults.set(message, forKey: Keys.lastRunMessage)
        await RebalanceNotifier.post(title: "\(market.title) 리밸런싱", body: message)
        return message
    }

    private static func perform(now: Date, defaults: UserDefaults) async throws -> String {
        guard Rebalance.marketIsOpen(now) else {
            return "정규장(평일 09:00–15:20)이 아니라 실행하지 않았습니다."
        }
        let store = CashWeightStore.shared
        let record = try await market.judgeToday(store: store)
        let plan = try await Rebalance.currentPlan(
            ticker: market.ticker,
            cashFraction: record.fraction,
            confidence: record.confidence
        )
        let today = CashWeightStore.seoulDay(for: now)
        let weight = "현금 \(percent(record.fraction)) 판단."
        switch decide(plan: plan, settings: .load(defaults), today: today) {
        case .skip(let reason):
            return "\(weight) \(reason)"
        case .send(let side, let quantity):
            // 응답을 못 받아도 같은 날 다시 보내지 않도록 주문 전에 기록합니다.
            defaults.set(today, forKey: Keys.lastOrderDay)
            let receipt = try await KoreaInvestmentAPIService.shared.orderDomesticCash(
                side: side,
                ticker: market.ticker,
                quantity: quantity
            )
            return "\(weight) \(plan.summary) 주문을 보냈습니다. 주문번호 \(receipt.orderNumber)"
        }
    }

    private static func won(_ amount: Int) -> String {
        amount.formatted(.number.grouping(.automatic)) + "원"
    }

    private static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }
}

extension CashWeightMarket {
    /// 오늘 스냅샷의 판단을 돌려줍니다. 이미 저장된 판단이 있으면 Jev에 다시 묻지 않습니다.
    @discardableResult
    func judgeToday(store: CashWeightStore = .shared) async throws -> CashWeightRecord {
        let snapshot = try await makeSnapshot()
        if let saved = store.record(on: snapshot.asOf, ticker: ticker), !saved.samples.isEmpty {
            return saved
        }
        let client = try JevClient.fromEnvironment()
        let previous = store.history(ticker: ticker).first { $0.day < snapshot.asOf }?.fraction ?? 1
        _ = try await CashWeight.ask(
            snapshot: snapshot,
            previousFraction: previous,
            client: client,
            question: question,
            store: store
        )
        guard let record = store.record(on: snapshot.asOf, ticker: ticker) else {
            throw CashWeightError.missingScore
        }
        return record
    }
}

extension Rebalance {
    /// 계좌 잔고와 현재가로 오늘 주문 계획을 만듭니다.
    static func currentPlan(ticker: String, cashFraction: Double, confidence: Double) async throws -> RebalanceOrder {
        let api = KoreaInvestmentAPIService.shared
        async let balance = api.fetchDomesticStockBalance()
        async let price = api.domesticLastPrice(stockCode: ticker)
        let response = try await balance
        let holding = response.stockList?.first { $0.code == ticker }
        return order(
            cashFraction: cashFraction,
            confidence: confidence,
            cash: integer(response.accountSummary?.first?.orderableCash),
            held: integer(holding?.quantity),
            price: try await price
        )
    }
}
