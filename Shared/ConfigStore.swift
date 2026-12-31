import Foundation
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

    static func loadCachedConfig() -> AppConfig? {
        guard let data = try? Data(contentsOf: cacheFileURL) else { return nil }
        return try? JSONDecoder().decode(AppConfig.self, from: data)
    }

    static func saveCachedConfig(_ data: Data) {
        try? data.write(to: cacheFileURL, options: .atomic)
    }
}

/// 在线更新模式。默认混合：数据自动同步，页面结构变化等用户确认。
enum UpdateMode: String, CaseIterable, Identifiable {
    case auto = "自动更新"
    case manual = "手动确认"
    case hybrid = "混合"
    var id: String { rawValue }
}

/// 本地状态：勾选、待办完成/删除、页面顺序、提醒、通道队列。
/// 全部存共享 defaults（小组件可读），key 带页面 id。
enum LocalState {
    private static var defaults: UserDefaults { SharedStorage.defaults }

    static func isChecked(pageId: String, itemId: String) -> Bool {
        defaults.bool(forKey: "check.\(pageId).\(itemId)")
    }

    static func setChecked(_ checked: Bool, pageId: String, itemId: String) {
        defaults.set(checked, forKey: "check.\(pageId).\(itemId)")
        reloadWidgets()
    }

    static func checkedCount(page: PageConfig) -> Int {
        (page.items ?? []).filter { isChecked(pageId: page.id, itemId: $0.id) }.count
    }

    static func remainingCount(page: PageConfig) -> Int {
        (page.items ?? []).count - checkedCount(page: page)
    }

    static func isDeleted(pageId: String, itemId: String) -> Bool {
        defaults.bool(forKey: "deleted.\(pageId).\(itemId)")
    }

    static func setDeleted(_ deleted: Bool, pageId: String, itemId: String) {
        defaults.set(deleted, forKey: "deleted.\(pageId).\(itemId)")
        reloadWidgets()
    }

    /// 页面顺序（页 id 数组，负一屏恒第一由调用方保证）。
    static var pageOrder: [String] {
        get { defaults.stringArray(forKey: "pageOrder") ?? [] }
        set { defaults.set(newValue, forKey: "pageOrder") }
    }

    static func flag(_ key: String) -> Bool { defaults.bool(forKey: key) }
    static func setFlag(_ value: Bool, key: String) { defaults.set(value, forKey: key) }

    /// 通道离线队列：没 token / 没网时先存本地，有机会再发。
    static var channelQueue: [String] {
        get { defaults.stringArray(forKey: "channelQueue") ?? [] }
        set { defaults.set(newValue, forKey: "channelQueue") }
    }

    static func reloadWidgets() {
        #if os(watchOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

/// 配置拉取、缓存与更新策略。
/// 启动：缓存 → 内置样品 → 在线检查。离线时用缓存，不崩。
@MainActor
final class ConfigStore: ObservableObject {
    static let defaultConfigURL =
        "https://raw.githubusercontent.com/RainingZhen/watch-container/main/modules.json"

    @Published var config: AppConfig
    /// 等用户确认的新配置（手动/混合模式下结构变化时）。
    @Published var pendingConfig: AppConfig?
    @Published var statusText: String = ""
    @Published var isChecking = false
    @Published var configURLString: String {
        didSet { UserDefaults.standard.set(configURLString, forKey: "configURL") }
    }
    @Published var updateMode: UpdateMode {
        didSet { UserDefaults.standard.set(updateMode.rawValue, forKey: "updateMode") }
    }
    /// GitHub token 占位：用户在设置里填，只存本地，绝不硬编码。
    @Published var githubToken: String {
        didSet { UserDefaults.standard.set(githubToken, forKey: "githubToken") }
    }

    private var pendingData: Data?

    init() {
        self.configURLString =
            UserDefaults.standard.string(forKey: "configURL") ?? Self.defaultConfigURL
        self.updateMode =
            UpdateMode(rawValue: UserDefaults.standard.string(forKey: "updateMode") ?? "") ?? .hybrid
        self.githubToken = UserDefaults.standard.string(forKey: "githubToken") ?? ""
        self.config = SharedStorage.loadCachedConfig() ?? SampleData.config
    }

    var hasPendingUpdate: Bool { pendingConfig != nil }

    /// 按用户保存的顺序排页面，负一屏固定第一；配置里新增的页追加到末尾。
    var orderedPages: [PageConfig] {
        let order = LocalState.pageOrder
        let glance = config.pages.filter { $0.type == "glance" }
        let rest = config.pages.filter { $0.type != "glance" }
        let sorted = rest.sorted { a, b in
            let ia = order.firstIndex(of: a.id) ?? Int.max
            let ib = order.firstIndex(of: b.id) ?? Int.max
            return ia < ib
        }
        return glance + sorted
    }

    func savePageOrder(_ ids: [String]) {
        LocalState.pageOrder = ids
        objectWillChange.send()
        // 顺序回流：经通道发回 Muse，下次推配置不覆盖用户顺序。
        Task { await ChannelService.shared.send(
            action: "page-order", payload: ids.joined(separator: ","), store: self) }
    }

    /// 检查更新。manual=true 是用户点了「检查更新」。
    func checkForUpdate(manual: Bool) async {
        guard let url = URL(string: configURLString) else {
            statusText = "配置地址无效，用的是缓存"
            return
        }
        isChecking = true
        defer { isChecking = false }
        do {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                statusText = "检查失败（HTTP \(http.statusCode)），用的是缓存"
                return
            }
            let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
            guard decoded.version > config.version else {
                if manual { statusText = "已是最新 · \(updateMode.rawValue)更新" }
                pendingConfig = nil
                pendingData = nil
                return
            }
            let structureChanged =
                decoded.structureSignature != config.structureSignature
            let shouldAutoApply: Bool
            switch updateMode {
            case .auto: shouldAutoApply = true
            case .manual: shouldAutoApply = false
            case .hybrid: shouldAutoApply = !structureChanged
            }
            if shouldAutoApply {
                apply(decoded, data: data)
                statusText = "已更新到 v\(decoded.version)"
            } else {
                pendingConfig = decoded
                pendingData = data
                statusText = "有新版本 v\(decoded.version)，点更新应用"
            }
        } catch {
            statusText = "检查失败（离线？），用的是缓存"
        }
    }

    /// 用户确认后应用待更新配置。
    func applyPendingUpdate() {
        guard let pending = pendingConfig, let data = pendingData else { return }
        apply(pending, data: data)
        statusText = "已更新到 v\(pending.version)"
        pendingConfig = nil
        pendingData = nil
    }

    private func apply(_ newConfig: AppConfig, data: Data) {
        config = newConfig
        SharedStorage.saveCachedConfig(data)
        LocalState.reloadWidgets()
    }
}
