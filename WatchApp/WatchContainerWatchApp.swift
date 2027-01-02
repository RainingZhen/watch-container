import SwiftUI
import UserNotifications
import WatchKit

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
        if pageID == "parcel", let i = config.pages.firstIndex(where: { $0.id == "parcel" }) {
            let items = [
                ParcelItem(id: "demo-1", product: "手表表带", location: "南门驿站", code: "3-12-08", detail: "便利店旁"),
                ParcelItem(id: "demo-2", product: "充电线", location: "南门驿站", code: "1-06-23", detail: "便利店旁"),
                ParcelItem(id: "demo-3", product: "洗面奶", location: "东门丰巢柜", code: "861205", detail: "东门内侧"),
                ParcelItem(id: "demo-4", product: "保湿霜", location: "东门丰巢柜", code: "237046", detail: "东门内侧"),
                ParcelItem(id: "demo-5", product: "咖啡豆", location: "物业前台", code: "A-203", detail: "一楼大厅"),
                ParcelItem(id: "demo-6", product: "收纳盒", location: "北门驿站", code: "6-02-17"),
                ParcelItem(id: "demo-7", product: "厨房纸", location: "西侧快递柜", code: "620518"),
                ParcelItem(id: "demo-8", product: "运动袜", location: "一号楼大厅", code: "C-09")
            ]
            let counts = ["parcel-single": 1, "parcel-double": 2, "parcel-many": 8, "parcel-empty": 0]
            config.pages[i].parcels = Array(items.prefix(counts[scene ?? ""] ?? 5))
        }
        if pageID == "weather", scene != "weather-empty",
           let i = config.pages.firstIndex(where: { $0.id == pageID }) {
            let rainy = scene == "weather-rain"
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            let date = Date.now.addingTimeInterval(scene == "weather-stale" ? -10800 : 0)
            config.pages[i].subtitle = rainy ? "雨夹雪 · -3°C · -10~1°C" : "多云 · 6°C · 2~9°C"
            config.pages[i].rows = [
                InfoRow(label: "降雨", value: rainy ? "雨夹雪，预计午后转阴" : "4日夜间可能有小雨"),
                InfoRow(label: "AI 建议", value: rainy ? "外套选防风防水的，带把伞，走路留心台阶上的积雪。" : "毛衣搭厚外套，早晚出门加条围巾。"),
                InfoRow(label: "更新", value: formatter.string(from: date))
            ]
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

    // 从模拟器实际安装的扩展中取图，检查单色镂空和小尺寸。这里不模拟系统表盘。
    static var launcherSample: some View {
        let url = Bundle.main.bundleURL.appendingPathComponent("PlugIns/WatchWidget.appex")
        guard let widget = Bundle(url: url) else { fatalError("WatchWidget.appex missing") }
        let face = Image("AssistantFace", bundle: widget).renderingMode(.template).resizable()
        return VStack(spacing: 15) {
            face.frame(width: 88, height: 88).foregroundStyle(.white)
            HStack(spacing: 15) {
                face.frame(width: 20, height: 20).foregroundStyle(.white)
                face.frame(width: 28, height: 28).foregroundStyle(.cyan)
                face.frame(width: 36, height: 36).foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}
#endif

@main
struct WatchContainerWatchApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var pendingStateSync: Task<Void, Never>?
    @StateObject private var setupReceiver = WatchSetupReceiver()
    #if targetEnvironment(simulator)
    @StateObject private var store = WatchPreview.makeStore()
    #else
    @StateObject private var store = ConfigStore()
    #endif

    init() {
        UNUserNotificationCenter.current().delegate = WatchNotificationPresenter.shared
    }

    @MainActor
    private func scheduleRefresh() {
        #if targetEnvironment(simulator)
        if WatchPreview.pageID != nil { return }
        #endif
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: Date().addingTimeInterval(30 * 60), userInfo: nil
        ) { error in
            if error != nil { NSLog("Background refresh not scheduled") }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                #if targetEnvironment(simulator)
                .overlay {
                    if WatchPreview.scene == "launcher" { WatchPreview.launcherSample }
                }
                #endif
                .onReceive(NotificationCenter.default.publisher(for: LocalState.syncNotification)) { _ in
                    pendingStateSync?.cancel()
                    pendingStateSync = Task { @MainActor in
                        do { try await Task.sleep(for: .seconds(2)) } catch { return }
                        guard phase == .active, !Task.isCancelled else { return }
                        await store.checkForUpdate(manual: false, stateOnly: true)
                    }
                }
                .task(id: phase) {
                    #if targetEnvironment(simulator)
                    if WatchPreview.pageID != nil { return }
                    #endif
                    setupReceiver.update(store: store, active: phase == .active)
                    if phase == .background {
                        scheduleRefresh()
                        return
                    }
                    guard phase == .active else { return }
                    while !Task.isCancelled {
                        await store.checkForUpdate(manual: false)
                        do { try await Task.sleep(for: .seconds(300)) } catch { return }
                    }
                }
        }
        .backgroundTask(.appRefresh) { _ in
            await store.checkForUpdate(manual: false)
            await scheduleRefresh()
        }
    }
}
