import Foundation

/// The fixture never invokes GitHub or the system keychain.
enum PrivateConnectionTests {
    @MainActor
    static func run() async throws {
        let originalURL = SharedStorage.cacheFileURL
        let defaults = SharedStorage.defaults
        let store = ConfigStore(preferences: defaults)
        defer {
            SharedStorage.cacheFileURL = originalURL
            try? FileManager.default.removeItem(at: PrivateCache.url)
            store.disconnectSync()
        }
        let sample = String(repeating: "sample_", count: 4)
        let sha = String(repeating: "a", count: 40)
        let paths = PrivateDocuments.paths.union([WatchState.path])
        let entries = paths.map {
            ["path": $0, "mode": "100644", "type": "blob", "size": 2, "sha": sha] as [String: Any]
        }
        let directory = try JSONSerialization.data(withJSONObject: ["truncated": false, "tree": entries])
        let info = try JSONSerialization.data(withJSONObject: [
            "id": 34, "full_name": ConfigStore.syncRepository, "private": true,
            "visibility": "private", "default_branch": "main"
        ])
        var allowed = false
        store.testTransport = { request in
            guard allowed else { return (Data(), 401) }
            precondition(request.httpMethod == "GET")
            switch request.url!.path {
            case let path where path.hasSuffix("/git/trees/main"): return (directory, 200)
            case let path where path.hasSuffix("/git/blobs/" + sha):
                let blob = try JSONSerialization.data(withJSONObject: [
                    "sha": sha, "encoding": "base64", "size": 2, "content": "e30="
                ])
                return (blob, 200)
            default: return (info, 200)
            }
        }
        let denied = await store.connectSync(sample)
        precondition(denied == .denied && !store.syncConnected && WatchSecrets.load("sync") == nil)
        allowed = true
        // A missing cache folder must roll back the new key.
        SharedStorage.cacheFileURL = originalURL.appendingPathComponent("unwritable")
        let failed = await store.connectSync(sample)
        precondition(failed == .failed && !store.syncConnected && WatchSecrets.load("sync") == nil)
        SharedStorage.cacheFileURL = originalURL
        let success = await store.connectSync(sample)
        precondition(success == .connected && store.syncConnected && WatchSecrets.load("sync") == sample)
        let restored = ConfigStore(preferences: defaults)
        precondition(restored.syncConnected && !restored.isChecking)
        let bad = await restored.connectSync(sample)
        precondition(bad == .offline && restored.syncConnected && WatchSecrets.load("sync") == sample)
        print("Private connection, cache rollback and watch-only restart checks passed")
    }
}
