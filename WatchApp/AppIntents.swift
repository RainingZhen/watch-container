import AppIntents
import Foundation

/// Siri App Intents（免费签名下待实测）。
/// 打开待办：openAppWhenRun 打开 App，深链由 RootView 处理同类 URL；
/// 这里用 UserDefaults 记目标页，App 前台时 RootView 的 onOpenURL 之外再兜底。
struct OpenTodoIntent: AppIntent {
    static var title: LocalizedStringResource = "打开 Muse 待办"
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set("todo", forKey: "pendingPageId")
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
        // 先排队进本地通道队列，App 打开/有 token 时发出，不丢。
        var queue = LocalState.channelQueue
        queue.append("[voice] \(text)")
        LocalState.channelQueue = queue
        return .result(dialog: "好，我记下了，后台处理")
    }
}

struct CountdownIntent: AppIntent {
    static var title: LocalizedStringResource = "抢票倒计时"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let config = SharedStorage.loadCachedConfig() ?? SampleData.config
        let page = config.page(type: "countdown")
        let days = page?.daysRemaining ?? 0
        return .result(dialog: "距离抢票还有 \(days) 天，\(page?.subtitle ?? "")")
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
