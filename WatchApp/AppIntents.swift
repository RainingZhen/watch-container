import AppIntents
import Foundation

/// Siri App Intents（免费签名下待实测）。
/// 打开待办：openAppWhenRun 打开 App，深链由 RootView 处理同类 URL；
/// 这里用 UserDefaults 记目标页，App 前台时 RootView 的 onOpenURL 之外再兜底。
struct OpenTodoIntent: AppIntent {
    static var title: LocalizedStringResource = "打开 Muse 待办"
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        guard let id = SharedStorage.currentConfig().page(type: "todo")?.id else {
            return .result()
        }
        UserDefaults.standard.set(id, forKey: "pendingPageId")
        return .result()
    }
}

struct SayToClaudeIntent: AppIntent {
    static var title: LocalizedStringResource = "说给 Muse"

    @Parameter(title: "要说的话")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("说给 Muse：\(\.$text)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let saved = LocalState.enqueue(action: "voice", payload: text)
        if saved { return .result(dialog: "已存到手表发件箱，尚未发送") }
        return .result(dialog: "未能保存，请打开 Assistant 检查发件箱")
    }
}

struct CountdownIntent: AppIntent {
    static var title: LocalizedStringResource = "抢票倒计时"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let page = SharedStorage.currentConfig().page(id: "rail-ticket")
        let value = RailCountdown(target: page?.parsedTargetDate).text
        return .result(dialog: "抢票倒计时，\(value)")
    }
}

struct WatchContainerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenTodoIntent(),
            phrases: ["打开 \(.applicationName) 待办"],
            shortTitle: "打开待办",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: SayToClaudeIntent(),
            phrases: ["说给 \(.applicationName)"],
            shortTitle: "说给 Muse",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: CountdownIntent(),
            phrases: ["\(.applicationName) 抢票倒计时"],
            shortTitle: "抢票倒计时",
            systemImageName: "tram.fill"
        )
    }
}
