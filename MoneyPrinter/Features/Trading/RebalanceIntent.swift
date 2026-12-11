import AppIntents
import UserNotifications

/// 단축어 앱의 시간 자동화에서 실행하는 리밸런싱 동작입니다.
struct RebalanceIntent: AppIntent {
    static let title: LocalizedStringResource = "리밸런싱 실행"
    static let description = IntentDescription("오늘 현금 비중을 판단하고 계좌와 비교합니다. 앱 설정에서 실제 주문을 켜기 전에는 알림만 보냅니다.")
    /// Jev에 세 번 묻는 동안 백그라운드 시간 제한에 걸리지 않도록 앱을 열어 실행합니다.
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let message = await AutoRebalance.run()
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct MoneyPrinterShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RebalanceIntent(),
            phrases: ["\(.applicationName) 리밸런싱"],
            shortTitle: "리밸런싱 실행",
            systemImageName: "arrow.left.arrow.right.circle"
        )
    }
}

enum RebalanceNotifier {
    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func post(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
