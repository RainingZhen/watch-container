import Foundation

enum PrivateWatchSetupTests {
    @MainActor
    static func run() async throws {
        typealias Request = WatchSetup.Request
        let input = String(repeating: "sample_", count: 4)
        let first = UUID()
        let second = UUID()
        let prepare = Request(id: first, action: .prepare)!
        let authorize = Request(id: first, action: .authorize, token: " \(input)\n")!
        let status = Request(id: first, action: .status)!
        let next = Request(id: second, action: .prepare)!
        let nextAuth = Request(id: second, action: .authorize, token: input)!
        let nextStatus = Request(id: second, action: .status)!

        precondition(prepare.message["token"] == nil && status.message["token"] == nil)
        precondition(Request(authorize.message)?.token == input)
        precondition(Request(id: first, action: .authorize) == nil)
        for action in [WatchSetup.Action.prepare, .status, .connection] {
            precondition(Request(id: first, action: action, token: input) == nil)
        }
        for invalid in ["", String(repeating: "a", count: 19), input + "中",
                        input + " a", String(repeating: "x", count: 513)] {
            var message = authorize.message
            message["token"] = invalid
            precondition(Request(message) == nil)
        }
        var extra = prepare.message
        extra["token"] = input
        precondition(Request(extra) == nil)

        let inbox = WatchSetupInbox()
        var calls = 0
        @MainActor
        func send(_ request: Request, active: Bool = true, connected: Bool = false,
                  busy: Bool = false, at time: TimeInterval = 100,
                  outcome: WatchSetup.Result = .connected) -> WatchSetup.Result {
            let result = inbox.receive(request, active: active, connected: connected,
                                       busy: busy, uptime: time) { value in
                precondition(value == input)
                calls += 1
                return outcome
            }
            let reply = Request.reply(result, id: request.id)
            precondition(reply.count == 2 && reply["token"] == nil)
            precondition(reply["id"] as? String == request.id.uuidString)
            precondition(reply["result"] as? String == result.rawValue)
            precondition(Request.readReply(reply, id: request.id) == result)
            precondition(Request.readReply(reply, id: request.id == first ? second : first) == nil)
            return result
        }

        // 只等待内存中的测试回调，不用真实时钟模拟预检过期。
        @MainActor
        func waitForResult(_ query: Request) async throws -> WatchSetup.Result {
            for _ in 0..<200 {
                let result = send(query)
                if result != .checking { return result }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            preconditionFailure("Setup callback did not finish")
        }

        let lookup = Request(id: first, action: .connection)!
        precondition(send(lookup, active: false) == .inactive)
        precondition(send(lookup, connected: true, busy: true) == .alreadyConnected)
        precondition(send(lookup) == .ready)
        precondition(send(status) == .unknown)
        precondition(send(authorize) == .invalid)
        precondition(send(prepare, active: false) == .inactive)
        precondition(send(prepare, connected: true) == .alreadyConnected)
        precondition(send(prepare, busy: true) == .busy)
        precondition(send(authorize) == .invalid)
        precondition(send(prepare) == .ready)
        precondition(send(authorize, active: false) == .inactive)
        precondition(send(prepare) == .ready)
        precondition(send(authorize, connected: true) == .alreadyConnected)
        precondition(send(prepare) == .ready)
        precondition(send(authorize, busy: true) == .busy)
        precondition(send(prepare) == .ready)
        precondition(send(authorize, at: 115) == .invalid)
        precondition(send(prepare) == .ready)
        inbox.invalidatePreparation()
        precondition(send(authorize) == .invalid)
        precondition(send(next) == .ready)
        precondition(send(prepare) == .ready)
        precondition(send(nextAuth) == .invalid)
        precondition(calls == 0)

        // 同一个请求只能验证一次。等待验证期间其他请求不能插队。
        precondition(send(authorize, at: 114) == .checking)
        precondition(send(authorize) == .checking)
        precondition(send(status) == .checking)
        precondition(send(next) == .busy)
        let success = try await waitForResult(status)
        precondition(success == .connected && calls == 1)
        precondition(send(authorize, connected: true) == .connected)
        precondition(send(nextStatus) == .unknown)

        // 模拟用户断开后重新连接。前次成功的查询或授权不能影响新请求。
        precondition(send(next) == .ready)
        precondition(send(nextAuth, outcome: .offline) == .checking)
        precondition(send(status) == .unknown)
        let offline = try await waitForResult(nextStatus)
        precondition(offline == .offline && calls == 2)
        precondition(send(nextAuth) == .offline)
        precondition(send(authorize) == .invalid)
        let retry = UUID()
        precondition(send(Request(id: retry, action: .prepare)!) == .ready)
        let retryAuth = Request(id: retry, action: .authorize, token: input)!
        precondition(send(retryAuth, outcome: .failed) == .checking)
        let failed = try await waitForResult(Request(id: retry, action: .status)!)
        precondition(failed == .failed && calls == 3)
        precondition(send(nextStatus) == .unknown)
        print("Foreground watch setup, rejection, expiry, replay and reply checks passed")
    }
}
