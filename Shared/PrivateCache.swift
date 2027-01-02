import Foundation
import Security

/// 只在当前 App 的默认钥匙串保存连接信息，独立于重签后的 App Group 和公共配置。
enum WatchSecrets {
    #if STORE_CHECKS
    private static var testValues: [String: String] = [:]
    static func load(_ account: String) -> String? { testValues[account] }
    static func save(_ value: String, account: String) -> Bool {
        testValues[account] = value.isEmpty ? nil : value
        return true
    }
    #else
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "Assistant.PrivateSync",
         kSecAttrAccount as String: account]
    }

    static func load(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ value: String, account: String) -> Bool {
        let q = query(account)
        if value.isEmpty {
            let status = SecItemDelete(q as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let attrs: [String: Any] = [kSecValueData as String: Data(value.utf8),
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            return SecItemAdd(q.merging(attrs) { _, new in new } as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
    #endif
}

struct PrivateCache: Codable {
    let repoID: Int64
    let hashes: [String: String]
    let files: [String: Data]

    static var url: URL { SharedStorage.cacheFileURL.appendingPathExtension("personal") }
    static func load() throws -> PrivateCache? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(PrivateCache.self, from: Data(contentsOf: url))
    }

    init(delta: PrivateDelta, previous: PrivateCache?) throws {
        guard previous == nil || previous?.repoID == delta.repoID else { throw PrivateRemote.Failure.changed }
        // 缺文件不是清空指令。防止只提交了一半时把个人列表退回样品。
        guard PrivateDocuments.paths.isSubset(of: Set(delta.hashes.keys)) else { throw PrivateRemote.Failure.invalid }
        var next: [String: Data] = [:]
        for (path, sha) in delta.hashes {
            if let data = delta.changed[path] { next[path] = data }
            else if previous?.hashes[path] == sha, let data = previous?.files[path] { next[path] = data }
            else { throw PrivateRemote.Failure.invalid }
        }
        self.repoID = delta.repoID
        self.hashes = delta.hashes
        self.files = next
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        #if os(watchOS) || os(iOS)
        try data.write(to: Self.url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: Self.url, options: .atomic)
        #endif
    }
}

struct WatchChange: Codable, Equatable {
    let kind: String
    let pageID: String
    let itemID: String
    let done: Bool
    let at: String
    var key: [String] { [kind, pageID, itemID] }
}

/// 只回传状态与稳定标识，绝不自动传语音、令牌、商品名、取件码或地址。
struct WatchState: Codable {
    static let path = "watch-state.json"
    var entries: [WatchChange] = []

    static func merging(_ pending: [WatchChange], with data: Data?) throws -> Data {
        var state = WatchState()
        if let data {
            guard let old = try? JSONDecoder().decode(WatchState.self, from: data) else {
                throw PrivateRemote.Failure.invalid
            }
            state = old
        }
        let changed = Set(pending.map(\.key))
        state.entries.removeAll { changed.contains($0.key) }
        state.entries.append(contentsOf: pending)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(state)
    }
}

extension LocalState {
    static let syncNotification = Notification.Name("AssistantWatchStateChanged")
    private static let changesKey = "pendingWatchChanges.v1"
    private static let syncLock = NSLock()

    private static var queued: [WatchChange] {
        get {
            guard let data = SharedStorage.defaults.data(forKey: changesKey) else { return [] }
            return (try? JSONDecoder().decode([WatchChange].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                SharedStorage.defaults.set(data, forKey: changesKey)
            }
        }
    }

    static var pendingChanges: [WatchChange] {
        syncLock.lock()
        defer { syncLock.unlock() }
        return queued
    }

    static func recordSyncChange(kind: String, pageID: String, itemID: String, done: Bool) {
        guard ["parcel", "todo", "hidden", "skincare"].contains(kind),
              SharedStorage.defaults.bool(forKey: "personalSyncEnabled") else { return }
        let item = WatchChange(kind: kind, pageID: pageID, itemID: itemID, done: done,
                               at: ISO8601DateFormatter().string(from: Date()))
        syncLock.lock()
        queued = queued.filter { $0.key != item.key } + [item]
        syncLock.unlock()
        NotificationCenter.default.post(name: syncNotification, object: nil)
    }

    static func acknowledge(_ sent: [WatchChange]) {
        syncLock.lock()
        defer { syncLock.unlock() }
        let snapshot = Dictionary(sent.map { ($0.key, $0) }, uniquingKeysWith: { _, last in last })
        queued = queued.filter { snapshot[$0.key] != $0 }
    }
}
