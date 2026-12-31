import Foundation

/// 双向通道（GitHub）：按钮动作 / 语音文字以 Issue 形式写入仓库，
/// Muse 轮询处理后 Bark 推回。token 由用户在设置里填，只存本地。
/// 没 token 或发送失败时进本地队列，不丢动作。
@MainActor
final class ChannelService {
    static let shared = ChannelService()
    private init() {}

    /// 返回 true=已发出，false=已排队（等 token/网络）。
    @discardableResult
    func send(action: String, payload: String, store: ConfigStore) async -> Bool {
        let record = "[\(action)] \(payload)"
        let token = store.githubToken.trimmingCharacters(in: .whitespaces)
        let repo = store.config.channel?.repo ?? "RainingZhen/watch-container"
        guard !token.isEmpty,
              let url = URL(string: "https://api.github.com/repos/\(repo)/issues")
        else {
            LocalState.channelQueue.append(record)
            return false
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let body: [String: Any] = [
            "title": "[watch] \(action)",
            "body": payload,
            "labels": [store.config.channel?.issueLabel ?? "watch-action"]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                return true
            }
            LocalState.channelQueue.append(record)
            return false
        } catch {
            LocalState.channelQueue.append(record)
            return false
        }
    }
}
