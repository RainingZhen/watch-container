import Foundation
import Combine
#if os(watchOS)
import WidgetKit
#endif

/// App Group 标识，按重签规则动态推导，不写死。
/// WatchBridge v0.1.10 重签时把主 Bundle ID 改为
/// com.zhen.watchcontainer.<TeamID>，并生成共享组
/// group.com.zhen.watchcontainer.<TeamID>（见其 sideloader.rs）。
/// 因此从自身 Bundle ID 去掉 .watchkitapp(.widget) 后缀得到主 ID，
/// 再加 group. 前缀：原包得到 group.com.zhen.watchcontainer，
/// 重签后得到实际授权的共享组。Watch App 与 Widget 推导结果一致。
/// 免费签名下 entitlement 仍可能被剥掉，所有共享存储都做降级：
/// 拿不到共享容器就回退 App 自己的目录 / standard。
enum SharedStorage {
    static var appGroupId: String {
        var mainId = Bundle.main.bundleIdentifier ?? "com.zhen.watchcontainer"
        for suffix in [".watchkitapp.widget", ".watchkitapp"] where mainId.hasSuffix(suffix) {
            mainId = String(mainId.dropLast(suffix.count))
            break
        }
        return "group." + mainId
    }

    #if STORE_CHECKS
    static let defaults = UserDefaults(suiteName: "AssistantTests." + UUID().uuidString)!
    static var cacheFileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    #else
    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupId) ?? .standard
    }

    static var cacheFileURL: URL {
        if let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupId
        ) {
            return container.appendingPathComponent("modules-cache.json")
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("modules-cache.json")
    }

    #endif

    static func loadCachedConfig() -> AppConfig? {
        guard let data = try? Data(contentsOf: cacheFileURL),
              let config = try? JSONDecoder().decode(AppConfig.self, from: data),
              config.isUsable else { return nil }
        return config
    }

    // 只共享来源类别，不把用户配置地址写入小组件的共享容器。
    private static let customCacheKey = "cacheFromPersonalSource"
    static func noteLegacySource(custom: Bool) {
        if defaults.object(forKey: customCacheKey) == nil,
           FileManager.default.fileExists(atPath: cacheFileURL.path) {
            defaults.set(custom, forKey: customCacheKey)
        }
    }

    static func currentConfig() -> AppConfig {
        var bundled = SampleData.config
        guard let saved = loadCachedConfig() else { return bundled }
        // 自定义来源单独管理版本。默认源才跟随内置版本升级。
        guard !defaults.bool(forKey: customCacheKey), saved.version < bundled.version else { return saved }
        if saved.layout != nil { bundled.layout = saved.resolvedLayout }
        bundled.keepLocalParcels(from: saved)
        for index in bundled.pages.indices where bundled.pages[index].type == "todo" {
            if let old = saved.page(id: bundled.pages[index].id), old.type == "todo" {
                bundled.pages[index].items = old.items
            }
        }
        return bundled
    }

    static func saveCachedConfig(_ config: AppConfig, custom: Bool) throws {
        let data = try JSONEncoder().encode(config)
        try data.write(to: cacheFileURL, options: .atomic)
        defaults.set(custom, forKey: customCacheKey)
    }
}

/// 在线更新模式。默认混合：数据自动同步，页面结构变化等用户确认。
enum UpdateMode: String, CaseIterable, Identifiable {
    case auto = "自动更新"
    case manual = "手动确认"
    case hybrid = "混合"
    var id: String { rawValue }
}

enum LocalState {
    private static var defaults: UserDefaults { SharedStorage.defaults }

    static func isChecked(pageId: String, itemId: String) -> Bool {
        defaults.bool(forKey: "check.\(pageId).\(itemId)")
    }

    static func setChecked(_ checked: Bool, pageId: String, itemId: String) {
        defaults.set(checked, forKey: "check.\(pageId).\(itemId)")
        reloadWidgets()
    }

    // 待办沿用旧键。护肤旧键不含日期，保留但不把它算作今天的记录。
    static func isChecked(page: PageConfig, itemId: String, at date: Date = .now) -> Bool {
        guard page.type == "skincare" else {
            return isChecked(pageId: page.id, itemId: itemId)
        }
        guard let saved = defaults.object(forKey: "daily.\(page.id).\(itemId)") as? Date else {
            return false
        }
        return Calendar.current.isDate(saved, inSameDayAs: date)
    }

    static func setChecked(_ checked: Bool, page: PageConfig, itemId: String, at date: Date = .now) {
        guard page.type == "skincare" else {
            setChecked(checked, pageId: page.id, itemId: itemId)
            return
        }
        let key = "daily.\(page.id).\(itemId)"
        if checked { defaults.set(date, forKey: key) }
        else { defaults.removeObject(forKey: key) }
        reloadWidgets()
    }

    static func visibleItems(page: PageConfig) -> [ChecklistItem] {
        let items = page.items ?? []
        guard page.type == "todo" else { return items }
        return items.filter { !isDeleted(pageId: page.id, itemId: $0.id) }
    }

    static func checkedCount(page: PageConfig, at date: Date = .now) -> Int {
        visibleItems(page: page).filter { isChecked(page: page, itemId: $0.id, at: date) }.count
    }

    static func remainingCount(page: PageConfig, at date: Date = .now) -> Int {
        visibleItems(page: page).filter { !isChecked(page: page, itemId: $0.id, at: date) }.count
    }

    static func isDeleted(pageId: String, itemId: String) -> Bool {
        defaults.bool(forKey: "deleted.\(pageId).\(itemId)")
    }

    static func setDeleted(_ deleted: Bool, pageId: String, itemId: String) {
        defaults.set(deleted, forKey: "deleted.\(pageId).\(itemId)")
        reloadWidgets()
    }

    /// v5 的全局 parcelDone 缺少单号，不能用它推断新包裹的状态。
    static func parcelDone(page: PageConfig) -> Bool {
        guard !page.parcelCode.isEmpty else { return false }
        return defaults.stringArray(forKey: "pickedUp.\(page.id)") == [page.parcelCode, page.location ?? ""]
    }

    static func setParcelDone(_ done: Bool, page: PageConfig) {
        guard !page.parcelCode.isEmpty else { return }
        let key = "pickedUp.\(page.id)"
        if done { defaults.set([page.parcelCode, page.location ?? ""], forKey: key) }
        else { defaults.removeObject(forKey: key) }
    }

    static var pageOrder: [String] {
        get { defaults.stringArray(forKey: "pageOrder") ?? [] }
        set { defaults.set(newValue, forKey: "pageOrder") }
    }

    static func flag(_ key: String) -> Bool { defaults.bool(forKey: key) }
    static func setFlag(_ value: Bool, key: String) { defaults.set(value, forKey: key) }

    /// 手表和 Siri 共用原队列。不自动重发，不把重复点击变成多次投递。
    private static let queueLock = NSLock()
    static var channelQueue: [String] {
        defaults.stringArray(forKey: "channelQueue") ?? []
    }

    @discardableResult
    static func enqueue(action: String, payload: String) -> Bool {
        let body = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return false }
        let record = "[\(action)] \(body)"
        queueLock.lock()
        defer { queueLock.unlock() }
        var queue = channelQueue
        if queue.contains(record) { return true }
        queue.append(record)
        defaults.set(queue, forKey: "channelQueue")
        return channelQueue.contains(record)
    }

    static func discard(record: String) {
        queueLock.lock()
        defer { queueLock.unlock() }
        var queue = channelQueue
        guard let index = queue.firstIndex(of: record) else { return }
        queue.remove(at: index)
        defaults.set(queue, forKey: "channelQueue")
    }

    static func reloadWidgets() {
        #if os(watchOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

/// 所有更新先校验，成功写入缓存后才发布给界面和小组件。
@MainActor
final class ConfigStore: ObservableObject {
    static let defaultConfigURL =
        "https://raw.githubusercontent.com/RainingZhen/watch-container/main/modules.json"

    @Published var config: AppConfig
    @Published private(set) var pendingConfig: AppConfig?
    @Published var statusText: String = ""
    @Published private(set) var isChecking = false
    @Published var configURLString: String {
        didSet {
            guard oldValue != configURLString else { return }
            preferences.set(configURLString, forKey: "configURL")
            pendingConfig = nil
            activeRequest = nil
            isChecking = false
            statusText = "地址已变更，请检查更新"
        }
    }
    @Published var updateMode: UpdateMode {
        didSet { preferences.set(updateMode.rawValue, forKey: "updateMode") }
    }
    @Published var githubToken: String {
        didSet { preferences.set(githubToken, forKey: "githubToken") }
    }
    /// 发件目标由用户在表上指定。在线配置没有设置发件目标的权限。
    @Published var privateRepo: String {
        didSet { preferences.set(privateRepo, forKey: "privateRepo") }
    }

    private let preferences: UserDefaults
    private var activeRequest: UUID?

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let source = preferences.string(forKey: "configURL") ?? Self.defaultConfigURL
        self.configURLString = source
        self.updateMode =
            UpdateMode(rawValue: preferences.string(forKey: "updateMode") ?? "") ?? .hybrid
        self.githubToken = preferences.string(forKey: "githubToken") ?? ""
        self.privateRepo = preferences.string(forKey: "privateRepo") ?? ""
        SharedStorage.noteLegacySource(custom: source != Self.defaultConfigURL)
        self.config = SharedStorage.currentConfig()
    }

    var hasPendingUpdate: Bool { pendingConfig != nil }

    /// 负一屏和首页固定，其余按本机顺序排列。新增页保持配置中的相对顺序。
    var orderedPages: [PageConfig] {
        let order = LocalState.pageOrder
        let fixed = config.pages.filter { $0.type == "glance" } +
            config.pages.filter { $0.id == "rail-ticket" }
        let rest = config.pages.filter { $0.type != "glance" && $0.id != "rail-ticket" }
        return fixed + rest.sorted {
            (order.firstIndex(of: $0.id) ?? Int.max) < (order.firstIndex(of: $1.id) ?? Int.max)
        }
    }

    func savePageOrder(_ ids: [String]) {
        let movable = Set(config.pages.filter { $0.type != "glance" && $0.id != "rail-ticket" }.map(\.id))
        LocalState.pageOrder = ids.filter { movable.contains($0) }
        objectWillChange.send()
    }

    /// 旧请求即使在切换地址后才返回，也不可覆盖新来源的状态或缓存。
    func checkForUpdate(manual: Bool) async {
        guard !isChecking else { return }
        guard let url = URL(string: configURLString),
              url.scheme?.lowercased() == "https", url.host != nil else {
            statusText = "配置地址无效，请检查 HTTPS 地址"
            return
        }
        let id = UUID()
        activeRequest = id
        isChecking = true
        defer {
            if activeRequest == id {
                activeRequest = nil
                isChecking = false
            }
        }
        do {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            guard activeRequest == id else { return }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                statusText = "下载失败，保留当前配置"
                return
            }
            receive(data, manual: manual)
        } catch {
            if activeRequest == id { statusText = "网络检查失败，保留当前配置" }
        }
    }

    func receive(_ data: Data, manual: Bool) {
        guard let decoded = try? JSONDecoder().decode(AppConfig.self, from: data), decoded.isUsable else {
            statusText = "配置无效，保留当前版本"
            return
        }
        guard decoded.version > config.version else {
            pendingConfig = nil
            if manual {
                statusText = decoded.version == config.version
                    ? "配置已是最新" : "线上版本较旧，保留 v\(config.version)"
            }
            return
        }
        let structureChanged = decoded.structureSignature != config.structureSignature
        pendingConfig = decoded
        if updateMode == .auto || (updateMode == .hybrid && !structureChanged) {
            applyPendingUpdate()
        } else {
            statusText = "有新版本 v\(decoded.version)，待确认"
        }
    }

    @discardableResult
    func applyPendingUpdate() -> Bool {
        guard var pending = pendingConfig, pending.version > config.version else {
            pendingConfig = nil
            statusText = "无需更新"
            return false
        }
        pending.keepLocalParcels(from: config)
        do {
            try SharedStorage.saveCachedConfig(pending, custom: configURLString != Self.defaultConfigURL)
        } catch {
            statusText = "无法保存，仍在用 v\(config.version)"
            return false
        }
        config = pending
        pendingConfig = nil
        statusText = "已更新到 v\(pending.version)"
        LocalState.reloadWidgets()
        return true
    }
}
