import SwiftUI
import UserNotifications

#if targetEnvironment(simulator)
/// Only the CI simulator sets this environment variable. Use the checked-out
/// configuration and wait for the requested page to become the active tab.
enum WatchPreview {
    static let scene = ProcessInfo.processInfo.environment["WATCH_PREVIEW_SCENE"].flatMap { $0.isEmpty ? nil : $0 }
    static let pageID = ProcessInfo.processInfo.environment["WATCH_PREVIEW_PAGE"]

    @MainActor
    static func makeStore() -> ConfigStore {
        let store = ConfigStore()
        guard let pageID else { return store }
        guard let url = Bundle.main.url(forResource: "preview-modules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              var config = try? JSONDecoder().decode(AppConfig.self, from: data),
              config.page(id: pageID) != nil else {
            fatalError("Preview configuration or page missing")
        }
        // 只给这次模拟器进程设置相对时间，真实 IPA 不包含预览代码或测试配置。
        let samples: [String: TimeInterval] = ["rail-hours": 19945, "rail-seconds": 295, "rail-open": -60]
        if let scene, let seconds = samples[scene],
           let i = config.pages.firstIndex(where: { $0.id == pageID }) {
            config.pages[i].targetDate = ISO8601DateFormatter().string(from: Date.now.addingTimeInterval(seconds))
            config.pages[i].subtitle = "模拟开售 · 仅供预览"
            config.pages[i].body = "正式开售时间保持不变"
        }
        store.config = config
        UserDefaults.standard.set(pageID, forKey: "pendingPageId")
        return store
    }

    static func record(pageID: String) {
        guard Self.pageID != nil else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("selected-page")
        try? Data(pageID.utf8).write(to: file, options: .atomic)
    }
}
#endif

@main
struct WatchContainerWatchApp: App {
    #if targetEnvironment(simulator)
    @StateObject private var store = WatchPreview.makeStore()
    #else
    @StateObject private var store = ConfigStore()
    #endif

    init() {
        UNUserNotificationCenter.current().delegate = WatchNotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task {
                    #if targetEnvironment(simulator)
                    if WatchPreview.pageID != nil { return }
                    #endif
                    await store.checkForUpdate(manual: false)
                }
        }
    }
}
