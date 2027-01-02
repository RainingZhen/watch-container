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
        let base = baseConfig()
        guard let cache = try? PrivateCache.load() else { return base }
        return (try? PrivateDocuments.applying(cache.files, to: base)) ?? base
    }

    static func baseConfig() -> AppConfig {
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
        recordSyncChange(kind: "todo", pageID: pageId, itemID: itemId, done: checked)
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
        recordSyncChange(kind: "skincare", pageID: page.id, itemID: itemId, done: checked)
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
        recordSyncChange(kind: "hidden", pageID: pageId, itemID: itemId, done: deleted)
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
        didSet {
            if WatchSecrets.save(githubToken, account: "outbox") {
                preferences.removeObject(forKey: "githubToken")
            } else { statusText = "发件箱令牌未保存" }
        }
    }
    /// 发件目标由用户在表上指定。在线配置没有设置发件目标的权限。
    @Published var privateRepo: String {
        didSet { preferences.set(privateRepo, forKey: "privateRepo") }
    }

    private let preferences: UserDefaults
    private var activeRequest: UUID?
    @Published private(set) var syncConnected: Bool
    @Published private(set) var syncStatus = ""
    private var lastCheck: Date?

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let source = preferences.string(forKey: "configURL") ?? Self.defaultConfigURL
        self.configURLString = source
        self.updateMode =
            UpdateMode(rawValue: preferences.string(forKey: "updateMode") ?? "") ?? .hybrid
        let old = preferences.string(forKey: "githubToken") ?? ""
        let outbox = WatchSecrets.load("outbox") ?? old
        self.githubToken = outbox
        if !old.isEmpty, WatchSecrets.save(outbox, account: "outbox") {
            preferences.removeObject(forKey: "githubToken")
        }
        self.syncConnected = SharedStorage.defaults.bool(forKey: "personalSyncEnabled")
        self.privateRepo = preferences.string(forKey: "privateRepo") ?? ""
        SharedStorage.noteLegacySource(custom: source != Self.defaultConfigURL)
        self.config = SharedStorage.currentConfig()
    }

    var hasPendingUpdate: Bool { pendingConfig != nil }

    // 与发件箱、公开配置隔离。服务地址不接受远程配置覆盖。
    static let syncRepository = "RainingZhen/assistant-data"

    private static func syncError(_ error: Error) -> String {
        if let message = (error as? LocalizedError)?.errorDescription { return message }
        return "个人同步未完成，保留缓存"
    }

    #if STORE_CHECKS
    var testTransport: PrivateRemote.Transport?
    #endif

    @discardableResult
    func connectSync(_ input: String) async -> WatchSetup.Result {
        guard !isChecking else { return .busy }
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { syncStatus = "请填写专用令牌"; return .invalid }
        let wasConnected = syncConnected
        let id = UUID()
        activeRequest = id
        isChecking = true
        syncStatus = "正在验证私库…"
        defer {
            if activeRequest == id {
                activeRequest = nil
                isChecking = false
                statusText = syncStatus
            }
        }
        do {
            try await syncPrivate(token: token, id: id, connecting: true)
            guard activeRequest == id, syncConnected else { return .failed }
            return .connected
        } catch {
            guard activeRequest == id else { return .unknown }
            if !wasConnected && syncConnected {
                syncStatus = "已连接，待回传手表操作"
                return .pendingWrites
            }
            syncStatus = Self.syncError(error)
            if let failure = error as? PrivateRemote.Failure {
                switch failure {
                case .denied: return .denied
                case .unavailable: return .offline
                case .settings: return .invalid
                default: break
                }
            }
            return .failed
        }
    }

    func disconnectSync() {
        guard !isChecking else { return }
        guard WatchSecrets.save("", account: "sync") else {
            syncStatus = "无法移除钥匙串中的令牌"
            return
        }
        syncConnected = false
        SharedStorage.defaults.set(false, forKey: "personalSyncEnabled")
        syncStatus = "同步已关闭，本地记录保留"
        statusText = syncStatus
    }

    private func syncPrivate(token: String, id: UUID, connecting: Bool = false) async throws {
        let previous = try PrivateCache.load()
        #if STORE_CHECKS
        guard let testTransport else { throw PrivateRemote.Failure.unavailable }
        let remote = PrivateRemote(repo: Self.syncRepository, token: token, transport: testTransport)
        #else
        let remote = PrivateRemote(repo: Self.syncRepository, token: token)
        #endif
        let delta = try await remote.fetch(known: previous?.hashes ?? [:],
                                           paths: PrivateDocuments.paths.union([WatchState.path]),
                                           pinnedID: previous?.repoID)
        guard activeRequest == id else { return }
        try Task.checkCancellation()
        let cache = try PrivateCache(delta: delta, previous: previous)
        let merged = try PrivateDocuments.applying(cache.files, to: SharedStorage.baseConfig())
        let order = try PrivateDocuments.pageOrder(cache.files)
        let oldOrder = try PrivateDocuments.pageOrder(previous?.files ?? [:])
        let count = PrivateDocuments.paths.filter { previous?.hashes[$0] != delta.hashes[$0] }.count
        let original = connecting ? WatchSecrets.load("sync") : nil
        if connecting && !WatchSecrets.save(token, account: "sync") { throw SyncStorageFailure.keychain }
        do {
            if previous?.hashes != delta.hashes { try cache.save() }
        } catch {
            if connecting && !WatchSecrets.save(original ?? "", account: "sync") {
                throw SyncStorageFailure.keychain
            }
            throw error
        }
        if connecting {
            SharedStorage.defaults.set(true, forKey: "personalSyncEnabled")
            syncConnected = true
        }
        if count > 0 || connecting {
            config = merged
            if let order, order != oldOrder { savePageOrder(order) }
            LocalState.reloadWidgets()
        }
        syncStatus = connecting ? "已连接私人仓库" : (count > 0 ? "已更新 \(count) 项" : "个人数据已是最新")
        let pending = LocalState.pendingChanges
        if !pending.isEmpty {
            let data = try WatchState.merging(pending, with: cache.files[WatchState.path])
            try await remote.putState(data, expectedSHA: cache.hashes[WatchState.path], pinnedID: cache.repoID)
            guard activeRequest == id else { return }
            LocalState.acknowledge(pending)
            syncStatus = "已同步 \(pending.count) 项操作"
        }
    }

    private enum SyncStorageFailure: LocalizedError {
        case keychain
        var errorDescription: String? { "钥匙串保存失败，请重新连接" }
    }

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

    /// 在线布局和私有内容独立检查。快速切回应用时复用刚完成的结果。
    func checkForUpdate(manual: Bool, stateOnly: Bool = false) async {
        guard !isChecking else { return }
        if stateOnly && (!syncConnected || LocalState.pendingChanges.isEmpty) { return }
        if !stateOnly, !manual, let lastCheck, Date().timeIntervalSince(lastCheck) < 30,
           LocalState.pendingChanges.isEmpty { return }
        let id = UUID()
        activeRequest = id
        isChecking = true
        defer {
            if activeRequest == id {
                activeRequest = nil
                isChecking = false
            }
        }
        let prior = config.version
        if !stateOnly { statusText = "正在更新…" }
        if syncConnected {
            guard let token = WatchSecrets.load("sync") else {
                statusText = "请解锁或重新连接私库"
                syncStatus = statusText
                return
            }
            do {
                try await syncPrivate(token: token, id: id)
            } catch {
                guard activeRequest == id else { return }
                syncStatus = Self.syncError(error)
                statusText = syncStatus
                if !stateOnly && !Task.isCancelled {
                    await checkPublic(id: id, manual: manual)
                    if activeRequest == id { statusText = syncStatus }
                }
                return
            }
        }
        guard !stateOnly, activeRequest == id, !Task.isCancelled else { return }
        await checkPublic(id: id, manual: manual)
        guard activeRequest == id, !Task.isCancelled else { return }
        lastCheck = Date()
        if hasPendingUpdate { statusText = "配置待确认 · 请进设置" }
        else if syncConnected, config.version == prior,
                statusText == "正在更新…" || statusText == "配置已是最新" || statusText.hasPrefix("线上版本较旧") {
            statusText = syncStatus
        } else if statusText == "正在更新…" { statusText = "已是最新" }
    }

    private func checkPublic(id: UUID, manual: Bool) async {
        guard let url = URL(string: configURLString),
              url.scheme?.lowercased() == "https", url.host != nil else {
            statusText = "配置地址无效，请检查 HTTPS 地址"
            return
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
        pending.keepLocalParcels(from: SharedStorage.baseConfig())
        let combined: AppConfig
        do {
            combined = try PrivateDocuments.applying(PrivateCache.load()?.files ?? [:], to: pending)
            try SharedStorage.saveCachedConfig(pending, custom: configURLString != Self.defaultConfigURL)
        } catch {
            statusText = "无法保存，仍在用 v\(config.version)"
            return false
        }
        config = combined
        pendingConfig = nil
        statusText = "已更新到 v\(pending.version)"
        LocalState.reloadWidgets()
        return true
    }
}
