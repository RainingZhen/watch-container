import Foundation

/// 拒绝跟随 GitHub 返回的重定向。仓库改名后，需要用户重新选择和核实目标。
private final class StopRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// 发件箱仅手动投递单条。既不读取 modules.json 的发件地址，也不自动重试旧消息。
@MainActor
final class ChannelService {
    static let shared = ChannelService()

    enum Failure: String, LocalizedError {
        case settings = "先在设置填写私有仓库 owner/repo 和访问令牌"
        case unavailable = "无法验证仓库，请检查网络、仓库名与访问权限"
        case notPrivate = "只允许发往已开启 Issues 的私有仓库"
        case changed = "仓库或消息已更改，请重新确认"
        case busy = "上一条还在发送中"
        case refused = "GitHub 未接受消息，已保留在发件箱"
        case uncertain = "未收到确认，消息已保留。重试前先核对私有仓库"
        var errorDescription: String? { rawValue }
    }

    private struct Repository: Decodable {
        let id: Int64
        let full_name: String
        let visibility: String
        let has_issues: Bool
        let `private`: Bool
    }

    private var verified: Repository?
    private var isSending = false
    private let transport: (URLRequest) async throws -> (Data, Int)

    // 测试传入本地替身，验证发送前的状态变化，全程无需联网。
    init(transport: @escaping (URLRequest) async throws -> (Data, Int) = { request in
        let (data, response) = try await URLSession.shared.data(for: request, delegate: StopRedirects())
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }) {
        self.transport = transport
    }

    private func lookup(_ store: ConfigStore) async throws -> (Repository, URLRequest) {
        let name = store.privateRepo.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = store.githubToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty,
              name.range(of: "^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$", options: .regularExpression) != nil,
              !name.hasSuffix("/."), !name.hasSuffix("/.."),
              let url = URL(string: "https://api.github.com/repos/\(name)") else {
            throw Failure.settings
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, status) = try? await transport(request), status == 200,
              let repo = try? JSONDecoder().decode(Repository.self, from: data) else {
            throw Failure.unavailable
        }
        guard repo.private, repo.visibility == "private", repo.has_issues else { throw Failure.notPrivate }
        guard name.caseInsensitiveCompare(repo.full_name) == .orderedSame,
              name == store.privateRepo.trimmingCharacters(in: .whitespacesAndNewlines),
              token == store.githubToken.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw Failure.changed
        }
        return (repo, request)
    }

    /// 返回需在发送确认框展示的仓库全名。
    func verify(store: ConfigStore) async throws -> String {
        verified = nil
        let (repo, _) = try await lookup(store)
        verified = repo
        return repo.full_name
    }

    func send(record: String, verifiedRepo: String, store: ConfigStore) async throws {
        guard !isSending else { throw Failure.busy }
        guard let target = verified, target.full_name == verifiedRepo,
              LocalState.channelQueue.contains(record) else { throw Failure.changed }
        verified = nil
        isSending = true
        defer { isSending = false }

        // 用户看到确认框后仓库可能已改名、转让、重建或公开。
        let (repo, original) = try await lookup(store)
        guard repo.id == target.id, repo.full_name == target.full_name,
              LocalState.channelQueue.contains(record) else { throw Failure.changed }
        var request = original
        request.url = original.url?.appendingPathComponent("issues")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let parts = record.split(separator: " ", maxSplits: 1)
        let action = parts.first.map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "title": "[watch] \(action ?? "message")",
            "body": parts.count == 2 ? String(parts[1]) : record,
            "labels": ["watch-action"]
        ] as [String: Any])
        try Task.checkCancellation()
        guard let (_, status) = try? await transport(request) else { throw Failure.uncertain }
        guard status == 201 else {
            if (400...499).contains(status) { throw Failure.refused }
            throw Failure.uncertain
        }
        LocalState.discard(record: record)
    }
}
