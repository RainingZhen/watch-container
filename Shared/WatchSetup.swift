import Foundation

/// 手机先询问手表是否可接收。凭据只随第二步的即时消息发送一次。
enum WatchSetup {
    enum Action: String { case connection, prepare, authorize, status }
    enum Result: String {
        case ready, checking, connected, pendingWrites, alreadyConnected, busy, inactive
        case invalid, denied, offline, failed, unknown
    }

    static func cleaned(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count <= 512, value.utf8.count >= 20,
              value.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return value
    }

    struct Request {
        let id: UUID
        let action: Action
        let token: String?

        init?(id: UUID, action: Action, token: String? = nil) {
            guard (action == .authorize) == (token != nil) else { return nil }
            if let token {
                guard let value = WatchSetup.cleaned(token) else { return nil }
                self.token = value
            } else { self.token = nil }
            self.id = id
            self.action = action
        }

        init?(_ message: [String: Any]) {
            guard let string = message["assistant.setup.v1"] as? String,
                  let action = Action(rawValue: string),
                  let idString = message["id"] as? String, let id = UUID(uuidString: idString),
                  message.count == (action == .authorize ? 3 : 2) else { return nil }
            self.init(id: id, action: action, token: message["token"] as? String)
        }

        var message: [String: Any] {
            var fields = ["assistant.setup.v1": action.rawValue, "id": id.uuidString]
            if let token { fields["token"] = token }
            return fields
        }

        static func reply(_ result: Result, id: UUID) -> [String: Any] {
            ["id": id.uuidString, "result": result.rawValue]
        }

        static func readReply(_ message: [String: Any], id: UUID) -> Result? {
            guard message.count == 2, message["id"] as? String == id.uuidString,
                  let value = message["result"] as? String else { return nil }
            return Result(rawValue: value)
        }
    }
}

#if os(watchOS) || STORE_CHECKS
/// 只在内存保留请求编号和结果。断线、重放或切换前台时不会再触发一次授权。
@MainActor
final class WatchSetupInbox {
    private var prepared: (id: UUID, expiry: TimeInterval)?
    private var last: (id: UUID, result: WatchSetup.Result)?

    func invalidatePreparation() { prepared = nil }

    func receive(_ request: WatchSetup.Request, active: Bool, connected: Bool, busy: Bool,
                 uptime: TimeInterval = ProcessInfo.processInfo.systemUptime,
                 connect: @escaping @MainActor (String) async -> WatchSetup.Result) -> WatchSetup.Result {
        // 冷启动手机时仅查询手表当前状态，不准备授权、不传令牌。
        if request.action == .connection {
            guard active else { return .inactive }
            return connected ? .alreadyConnected : .ready
        }
        if let last, last.id == request.id { return last.result }
        if request.action == .status { return .unknown }
        guard active else { return .inactive }
        guard !connected else { return .alreadyConnected }
        guard !busy, last?.result != .checking else { return .busy }
        if request.action == .prepare {
            prepared = (request.id, uptime + 15)
            return .ready
        }
        guard let candidate = prepared, candidate.id == request.id, candidate.expiry > uptime,
              let token = request.token else { return .invalid }
        prepared = nil
        let id = request.id
        last = (id, .checking)
        // 立即返回接收状态，不占着 WCSession 的回复等待网络请求。
        Task { @MainActor in
            let result = await connect(token)
            self.last = (id, result)
        }
        return .checking
    }
}
#endif
