import Foundation

struct PrivateDelta {
    let repoID: Int64
    let hashes: [String: String]
    let changed: [String: Data]
}

/// 只有本机设置可以选择仓库。文件取自同一次 main 目录快照，不使用仓库返回的下载地址。
struct PrivateRemote {
    typealias Transport = (URLRequest) async throws -> (Data, Int)

    enum Failure: String, LocalizedError {
        case settings = "请检查私有仓库名和令牌"
        case denied = "请检查私库权限和访问额度"
        case notPrivate = "仅允许同步私有仓库"
        case changed = "仓库或默认分支已变更"
        case invalid = "私库数据不完整或格式有误"
        case tooLarge = "私库文件过大"
        case conflict = "状态已变更，稍后重新同步"
        case unavailable = "私库暂时无法连接"
        case unconfirmed = "状态未确认，已留在手表"
        var errorDescription: String? { rawValue }
    }

    private struct Repository: Decodable {
        let id: Int64
        let full_name, visibility, default_branch: String
        let `private`: Bool
    }

    private struct Directory: Decodable {
        struct Entry: Decodable {
            let path, mode, type, sha: String
            let size: Int?
        }
        let truncated: Bool
        let tree: [Entry]
    }

    private struct Blob: Decodable {
        let sha, encoding, content: String
        let size: Int
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
    private static let maxFileBytes = 256 * 1024
    private let repo: String
    private let token: String
    private let transport: Transport

    init(repo: String, token: String, transport: @escaping Transport = { request in
        let (data, response) = try await PrivateRemote.session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }) {
        self.repo = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.transport = transport
    }

    private func request(_ suffix: String, body: Data? = nil) async throws -> Data {
        try Task.checkCancellation()
        guard let url = URL(string: "https://api.github.com/repos/\(repo)\(suffix)") else {
            throw Failure.settings
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.setValue("Assistant-Watch", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpMethod = "PUT"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        let data: Data, status: Int
        do { (data, status) = try await transport(req) }
        catch {
            try Task.checkCancellation()
            throw body == nil ? Failure.unavailable : Failure.unconfirmed
        }
        try Task.checkCancellation()
        if [401, 403, 404, 429].contains(status) { throw Failure.denied }
        if body != nil {
            if status == 409 || status == 422 { throw Failure.conflict }
            guard status == 200 || status == 201 else { throw Failure.unconfirmed }
        } else {
            guard status == 200 else { throw Failure.unavailable }
            guard data.count <= 1024 * 1024 else { throw Failure.tooLarge }
        }
        return data
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        let data = try await request(path)
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw Failure.invalid }
        return value
    }

    private func verify(_ pinnedID: Int64?) async throws -> Int64 {
        guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }),
              repo.range(of: #"^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$"#,
                         options: .regularExpression) != nil,
              !repo.hasSuffix("/."), !repo.hasSuffix("/..") else { throw Failure.settings }
        let info: Repository = try await get("")
        guard info.private, info.visibility == "private" else { throw Failure.notPrivate }
        guard info.id > 0, pinnedID == nil || info.id == pinnedID, info.default_branch == "main",
              info.full_name.caseInsensitiveCompare(repo) == .orderedSame else { throw Failure.changed }
        return info.id
    }

    private static func validSHA(_ value: String) -> Bool {
        value.count == 40 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    func fetch(known: [String: String], paths: Set<String>, pinnedID: Int64?) async throws -> PrivateDelta {
        guard paths.allSatisfy({ $0.range(of: #"^[a-zA-Z0-9_-]+\.json$"#, options: .regularExpression) != nil })
        else { throw Failure.settings }
        let id = try await verify(pinnedID)
        let directory: Directory = try await get("/git/trees/main")
        guard !directory.truncated else { throw Failure.invalid }
        var hashes: [String: String] = [:]
        var changed: [String: Data] = [:]
        var blobs: [String: Data] = [:]
        var total = 0
        for entry in directory.tree where paths.contains(entry.path) {
            guard entry.type == "blob", ["100644", "100755"].contains(entry.mode),
                  Self.validSHA(entry.sha), hashes[entry.path] == nil,
                  let size = entry.size, size >= 0 else { throw Failure.invalid }
            guard size <= Self.maxFileBytes else { throw Failure.tooLarge }
            total += size
            guard total <= 1024 * 1024 else { throw Failure.tooLarge }
            hashes[entry.path] = entry.sha
            guard known[entry.path] != entry.sha else { continue }
            // 初始化时多个空模块往往对应同一个 blob，本次同步只取一次。
            if let cached = blobs[entry.sha] {
                guard cached.count == size else { throw Failure.invalid }
                changed[entry.path] = cached
                continue
            }
            let blob: Blob = try await get("/git/blobs/\(entry.sha)")
            let compact = blob.content.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
            guard blob.sha == entry.sha, blob.size == size, blob.encoding == "base64",
                  let data = Data(base64Encoded: compact), data.count == size else { throw Failure.invalid }
            blobs[entry.sha] = data
            changed[entry.path] = data
        }
        return PrivateDelta(repoID: id, hashes: hashes, changed: changed)
    }

    /// 不覆盖刚刚由另一个写入方更新的状态；只有已核验的设备状态写回此固定文件。
    func putState(_ data: Data, expectedSHA: String?, pinnedID: Int64) async throws {
        guard data.count <= Self.maxFileBytes else { throw Failure.tooLarge }
        var payload = ["message": "Sync watch state", "content": data.base64EncodedString(), "branch": "main"]
        if let expectedSHA {
            guard Self.validSHA(expectedSHA) else { throw Failure.invalid }
            payload["sha"] = expectedSHA
        }
        let body = try JSONEncoder().encode(payload)
        _ = try await verify(pinnedID)
        _ = try await request("/contents/watch-state.json", body: body)
    }
}
