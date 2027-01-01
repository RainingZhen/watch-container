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
              let config = try? JSONDecoder().decode(AppConfig.self, from: data),
              config.page(id: pageID) != nil else {
            fatalError("Preview configuration or page missing")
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
