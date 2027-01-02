import Foundation
import Combine
import WatchConnectivity

/// 令牌只在用户输入和本次即时发送时短暂存在。手机不保存，不在后台补发。
@MainActor
final class PhoneSetup: NSObject, ObservableObject, WCSessionDelegate {
    @Published var input = ""
    @Published private(set) var availability = "正在连接 Apple Watch…"
    @Published private(set) var reachable = false
    @Published private(set) var progress = ""
    @Published private(set) var running = false
    @Published private(set) var linked = false

    private var active = false
    private var attempt: UUID?
    private var lookup: UUID?
    private var hasSent = false
    private var deadline: Task<Void, Never>?
    private var poll: Task<Void, Never>?

    var canSend: Bool { reachable && !running && WatchSetup.cleaned(input) != nil }

    func update(active: Bool, background: Bool) {
        self.active = active
        if background { input = "" }
        guard active else {
            lookup = nil
            if running { finish(hasSent ? .unknown : .inactive) }
            return
        }
        guard WCSession.isSupported() else { availability = "此设备不支持手表通信"; return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState == .notActivated { session.activate() }
        refresh(checkConnection: true)
    }

    private func refresh(checkConnection: Bool = false) {
        guard active, WCSession.isSupported() else { return }
        let session = WCSession.default
        if checkConnection { lookup = nil }
        reachable = false
        guard session.activationState == .activated else { availability = "正在连接 Apple Watch…"; return }
        if !session.isPaired { availability = "请先配对 Apple Watch" }
        else if !session.isWatchAppInstalled { availability = "等待手表安装 Assistant" }
        else if !session.isReachable { availability = "请在手表打开 Assistant 并保持亮屏" }
        else {
            reachable = true
            availability = "手表在线，可以发送"
            if checkConnection && !running { queryConnection() }
        }
    }

    func queryConnection() {
        guard active, reachable, !running,
              let request = WatchSetup.Request(id: UUID(), action: .connection) else { return }
        let id = request.id
        lookup = id
        WCSession.default.sendMessage(request.message, replyHandler: { [weak self] message in
            let answer = WatchSetup.Request.readReply(message, id: id)
            Task { @MainActor in
                guard let self, self.active, self.lookup == id, !self.running else { return }
                self.lookup = nil
                if answer == .alreadyConnected {
                    self.linked = true
                    self.input = ""
                    self.progress = "手表已连接私人仓库，无需再次粘贴。"
                } else if answer == .ready && self.linked {
                    self.linked = false
                    self.progress = ""
                }
            }
        }, errorHandler: { _ in })
    }

    func start() {
        guard active, canSend else { return }
        lookup = nil
        let id = UUID()
        attempt = id
        running = true
        hasSent = false
        progress = "正在确认手表是否就绪…"
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            guard let self, self.attempt == id else { return }
            self.finish(self.hasSent ? .unknown : .busy)
        }
        send(.prepare, id: id)
    }

    private func send(_ action: WatchSetup.Action, id: UUID) {
        guard attempt == id, active else { return }
        refresh()
        guard reachable else { finish(hasSent ? .unknown : .inactive); return }
        guard let request = WatchSetup.Request(id: id, action: action,
                                               token: action == .authorize ? input : nil) else {
            finish(.invalid)
            return
        }
        if action == .authorize {
            guard !hasSent else { return }
            hasSent = true
            input = ""
            progress = "已发送，等待手表接收…"
        }
        WCSession.default.sendMessage(request.message, replyHandler: { [weak self] reply in
            let result = WatchSetup.Request.readReply(reply, id: id) ?? .unknown
            Task { @MainActor in self?.handle(result, action: action, id: id) }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in
                guard let self, self.attempt == id else { return }
                self.refresh()
                self.finish(self.hasSent ? .unknown : .inactive)
            }
        })
    }

    private func handle(_ result: WatchSetup.Result, action: WatchSetup.Action, id: UUID) {
        guard active, attempt == id else { return }
        switch (action, result) {
        case (.prepare, .ready):
            send(.authorize, id: id)
        case (.prepare, .busy):
            progress = "手表正在更新，稍后自动检查是否就绪…"
            retryWithoutToken(.prepare, id: id)
        case (.authorize, .checking), (.status, .checking):
            progress = "手表已收到，正在验证私人仓库…"
            retryWithoutToken(.status, id: id)
        case (.prepare, .connected), (.prepare, .pendingWrites):
            finish(.unknown)
        default:
            finish(result)
        }
    }

    private func retryWithoutToken(_ action: WatchSetup.Action, id: UUID) {
        guard action != .authorize else { return }
        poll = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            self?.send(action, id: id)
        }
    }

    private func finish(_ result: WatchSetup.Result) {
        attempt = nil
        deadline?.cancel()
        poll?.cancel()
        running = false
        linked = result == .connected || result == .pendingWrites || result == .alreadyConnected
        if linked { input = "" }
        switch result {
        case .connected: progress = "手表已连接私人仓库。以后手表会自行同步。"
        case .pendingWrites: progress = "手表已连接，未回传的操作将在下次同步时重试。"
        case .alreadyConnected: progress = "手表已有授权，保留原连接。请在手表设置中管理。"
        case .inactive: progress = "手表未就绪，请在两端打开 Assistant 后再试。"
        case .busy: progress = "手表正在更新，请稍后再试。"
        case .invalid: progress = "请检查令牌是否完整，并保持两端亮屏。"
        case .denied: progress = "GitHub 未允许访问。请检查令牌和私库权限。"
        case .offline: progress = "手表暂时无法访问 GitHub，请检查手表网络。"
        case .failed: progress = "连接未完成，请查看手表设置中的个人同步提示。"
        case .unknown, .ready, .checking:
            progress = "结果未确认，请先查看手表的个人同步状态。"
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in
            if activationState == .activated { self.refresh(checkConnection: true) }
            else {
                self.reachable = false
                self.availability = "手表连接未就绪，请重新打开 Assistant"
            }
        }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh(checkConnection: true) }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh(checkConnection: true) }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in
            self.input = ""
            self.lookup = nil
            self.linked = false
            self.reachable = false
            self.availability = "正在切换手表…"
            if self.running { self.finish(self.hasSent ? .unknown : .inactive) }
        }
    }
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
