import Foundation
import Combine
import WatchConnectivity

@MainActor
final class WatchSetupReceiver: NSObject, ObservableObject, WCSessionDelegate {
    private weak var store: ConfigStore?
    private var active = false
    private let inbox = WatchSetupInbox()

    func update(store: ConfigStore, active: Bool) {
        self.store = store
        self.active = active
        if !active { inbox.invalidatePreparation(); return }
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState != .activated { session.activate() }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {}

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard let request = WatchSetup.Request(message) else {
            replyHandler([:])
            return
        }
        Task { @MainActor in
            guard let store = self.store else {
                replyHandler(WatchSetup.Request.reply(.inactive, id: request.id))
                return
            }
            let result = self.inbox.receive(request, active: self.active, connected: store.syncConnected,
                                            busy: store.isChecking) { [weak self] token in
                guard self?.active == true else { return .inactive }
                guard !store.syncConnected else { return .alreadyConnected }
                return await store.connectSync(token)
            }
            replyHandler(WatchSetup.Request.reply(result, id: request.id))
        }
    }
}
