import Foundation
import Testing
@testable import MoneyPrinter

struct BacktestTests {
    private let days = 5

    /// 1,000원부터 하루 10원씩 오르는 일봉.
    private func bars() -> [IndexDailyBar] {
        pricedBars { index in Double(1_000 + index * 10) }
    }

    /// 마지막 날만 `lastClose`이고 앞날은 100인 일봉. 고점 대비 낙폭을 만들 때 씁니다.
    private func bars(lastClose: Double) -> [IndexDailyBar] {
        pricedBars { index in
            index == MarketSnapshot.requiredBarCount + days - 1 ? lastClose : 100
        }
    }

    private func pricedBars(_ close: (Int) -> Double) -> [IndexDailyBar] {
        (0 ..< MarketSnapshot.requiredBarCount + days).map { index in
            let date = Calendar(identifier: .gregorian).date(byAdding: .day, value: index, to: Date(timeIntervalSince1970: 1_700_000_000))!
            let ymd = date.formatted(.iso8601.year().month().day().dateSeparator(.omitted))
            let price = close(index)
            return IndexDailyBar(date: ymd, close: price, high: price)
        }
    }

    /// 판단 후보일 `days`개 가운데 첫날부터 `Backtest.decisionInterval`마다 고른 거래일. `yyyy-MM-dd`
    private func decisionDays(_ all: [IndexDailyBar]) -> [String] {
        Array(all.dropLast().suffix(days)).enumerated()
            .filter { $0.offset % Backtest.decisionInterval == 0 }
            .map { MarketSnapshot.isoDate($0.element.date) }
    }

    @Test func allInMatchesBuyAndHold() async throws {
        let result = try await Backtest.simulate(bars: bars(), startingCash: 1_000_000) { _ in
            BacktestDecision(score: 0, confidence: 1)
        }
        #expect(result.count == decisionDays(bars()).count)
        #expect(result.first?.traded == true)
        #expect(result.dropFirst().allSatisfy { !$0.traded })
        #expect(result.allSatisfy { $0.equity == $0.buyHoldEquity })

        let summary = try #require(BacktestSummary(days: result, startingCash: 1_000_000))
        #expect(summary.tradeCount == 1)
        #expect(summary.returnPct > 0)
        #expect(summary.maxDrawdownPct == 0)
    }

    @Test func lowConfidenceNeverTrades() async throws {
        let result = try await Backtest.simulate(bars: bars(), startingCash: 1_000_000) { _ in
            BacktestDecision(score: 0, confidence: 0.4)
        }
        #expect(result.allSatisfy { !$0.traded && $0.equity == 1_000_000 })
        #expect(result.last.map { $0.buyHoldEquity > 1_000_000 } == true)
    }

    @Test func decisionsOnlySeePastBars() async throws {
        let all = bars()
        var seen: [String] = []
        _ = try await Backtest.simulate(bars: all, startingCash: 1_000_000) { snapshot in
            seen.append(snapshot.asOf)
            return BacktestDecision(score: 4, confidence: 1)
        }
        #expect(seen == decisionDays(all))
    }

    @Test func savedRunKeepsJevDecisions() async throws {
        let result = try await Backtest.simulate(bars: bars(), startingCash: 1_000_000) { _ in
            BacktestDecision(score: 1, confidence: 0.8, model: "jev-test", inputTokens: 42, responseJSON: "{}")
        }
        let run = BacktestRun(ticker: "069500", ranAt: Date(timeIntervalSince1970: 0), startingCash: 1_000_000, days: result)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(BacktestRun.self, from: encoder.encode(run))

        #expect(decoded.days.count == decisionDays(bars()).count)
        #expect(decoded.days.first?.action == result.first?.action)
        let decision = try #require(decoded.days.last?.decision)
        #expect(decision.decisionDay == decisionDays(bars()).last)
        #expect(decision.score == 1 && decision.confidence == 0.8)
        #expect(decision.model == "jev-test" && decision.inputTokens == 42 && decision.responseJSON == "{}")
    }

    @Test func scoreRoundsToTheNearestCashBucket() throws {
        let rising = try MarketSnapshot(bars: bars())
        #expect(CashWeight.resolve(score: 0.4, confidence: 1, snapshot: rising, previousFraction: 0).fraction == 0)
        #expect(CashWeight.resolve(score: 1.5, confidence: 1, snapshot: rising, previousFraction: 0).fraction == 0.5)
        #expect(CashWeight.resolve(score: 2.5, confidence: 1, snapshot: rising, previousFraction: 0).fraction == 0.5)
    }

    @Test func scoreNearTheBoundaryKeepsThePreviousBucket() throws {
        let rising = try MarketSnapshot(bars: bars())
        #expect(CashWeight.resolve(score: 0.55, confidence: 1, snapshot: rising, previousFraction: 0).fraction == 0)
        #expect(CashWeight.resolve(score: 0.65, confidence: 1, snapshot: rising, previousFraction: 0).fraction == 0.25)
        #expect(CashWeight.resolve(score: 0.45, confidence: 1, snapshot: rising, previousFraction: 0.25).fraction == 0.25)
        #expect(CashWeight.resolve(score: 0.35, confidence: 1, snapshot: rising, previousFraction: 0.25).fraction == 0)
    }

    @Test func shallowDrawdownCapsCashAtHalf() throws {
        let mild = try MarketSnapshot(bars: bars(lastClose: 95))
        let weight = CashWeight.resolve(score: 3.55, confidence: 1, snapshot: mild, previousFraction: 0)
        #expect(weight.fraction == 0.5)
        #expect(mild.drawdownFrom200dHighPct > CashWeight.deepDrawdownPct)
    }

    @Test func deepBreakForcesFullCashUntilAveragesRecover() throws {
        let broken = try MarketSnapshot(bars: bars(lastClose: 80))
        let forced = CashWeight.resolve(score: 1, confidence: 1, snapshot: broken, previousFraction: 0)
        #expect(forced.fraction == 1)
        #expect(forced.heldPrevious == false)

        let held = CashWeight.resolve(score: 0, confidence: 1, snapshot: broken, previousFraction: 1)
        #expect(held.fraction == 1)
        #expect(held.heldPrevious == false)
    }

    @Test func defensiveCashStaysUntilBothAveragesAreReclaimed() throws {
        let mild = try MarketSnapshot(bars: bars(lastClose: 95))
        let held = CashWeight.resolve(score: 0, confidence: 1, snapshot: mild, previousFraction: 1)
        #expect(held.fraction == 1)
        #expect(held.heldPrevious == true)

        let rising = try MarketSnapshot(bars: bars())
        let released = CashWeight.resolve(score: 0, confidence: 1, snapshot: rising, previousFraction: 1)
        #expect(released.fraction == 0)
        #expect(released.heldPrevious == false)
    }

    @Test func maskedSnapshotHidesDateTickerAndPrice() throws {
        let snapshot = try MarketSnapshot(bars: bars(), ticker: "449180").masked()
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
        #expect(!json.contains("449180"))
        #expect(!json.contains("latest_closing_price"))
        #expect(snapshot.asOf.isEmpty)
    }
}
