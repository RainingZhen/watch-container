import Foundation

#if !STORE_CHECKS
#error("Pass -D STORE_CHECKS to use the isolated defaults and temporary cache.")
#endif

@main
struct StoreChecks {
    @MainActor
    static func main() async throws {
        let cacheURL = SharedStorage.cacheFileURL
        defer { try? FileManager.default.removeItem(at: cacheURL) }
        let defaults = SharedStorage.defaults
        let bundled = SampleData.config
        precondition(bundled.isUsable)
        if let file = CommandLine.arguments.dropFirst().first {
            let source = try Data(contentsOf: URL(fileURLWithPath: file))
            let config = try JSONDecoder().decode(AppConfig.self, from: source)
            precondition(config.isUsable)
        }

        var old = bundled
        old.version -= 1
        old.layout = LayoutConfig(fontScale: 0.95)
        let parcelIndex = old.pages.firstIndex { $0.type == "parcel" }!
        old.pages[parcelIndex].code = "sample-A"
        old.pages[parcelIndex].location = "sample-counter"
        try SharedStorage.saveCachedConfig(old, custom: true)
        precondition(SharedStorage.currentConfig().version == old.version)
        try SharedStorage.saveCachedConfig(old, custom: false)
        let store = ConfigStore(preferences: defaults)
        precondition(store.config.version == bundled.version)
        precondition(store.config.resolvedLayout.resolvedFontScale == 0.95)
        var parcel = store.config.pages[parcelIndex]
        precondition(parcel.parcelCode == "sample-A")
        LocalState.setParcelDone(true, page: parcel)
        precondition(LocalState.parcelDone(page: parcel))
        parcel.code = "sample-B"
        precondition(!LocalState.parcelDone(page: parcel))
        parcel.code = "sample-A"
        parcel.location = "another-counter"
        precondition(!LocalState.parcelDone(page: parcel))

        let skin = bundled.page(type: "skincare")!
        let now = Date()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        let item = skin.items!.first!.id
        LocalState.setChecked(true, pageId: skin.id, itemId: item)
        precondition(!LocalState.isChecked(page: skin, itemId: item, at: now))
        LocalState.setChecked(true, page: skin, itemId: item, at: now)
        precondition(LocalState.checkedCount(page: skin, at: now) == 1)
        precondition(LocalState.checkedCount(page: skin, at: tomorrow) == 0)

        var todo = bundled.page(type: "todo")!
        todo.items = [ChecklistItem(id: "one", title: "one"), ChecklistItem(id: "two", title: "two")]
        LocalState.setChecked(true, pageId: todo.id, itemId: "one")
        LocalState.setDeleted(true, pageId: todo.id, itemId: "two")
        precondition(LocalState.visibleItems(page: todo).count == 1)
        precondition(LocalState.checkedCount(page: todo, at: tomorrow) == 1)
        precondition(LocalState.remainingCount(page: todo) == 0)
        LocalState.setDeleted(false, pageId: todo.id, itemId: "two")
        precondition(LocalState.remainingCount(page: todo) == 1)
        store.savePageOrder([todo.id, "glance", "rail-ticket", skin.id])
        precondition(store.orderedPages.prefix(4).map(\.id) == ["glance", "rail-ticket", todo.id, skin.id])
        precondition(LocalState.channelQueue.isEmpty)

        func check(_ incoming: AppConfig) throws {
            store.receive(try JSONEncoder().encode(incoming), manual: true)
        }
        var newer = bundled
        newer.version += 1
        store.updateMode = .auto
        for invalidPages in [[], newer.pages + [newer.pages[0]],
                             newer.pages.filter { $0.type != "glance" },
                             newer.pages.filter { $0.id != "rail-ticket" }] {
            var invalid = newer
            invalid.pages = invalidPages
            try check(invalid)
            precondition(store.config.version == bundled.version && !store.hasPendingUpdate)
        }
        store.updateMode = .manual
        try check(newer)
        precondition(store.hasPendingUpdate)
        store.configURLString = "https://example.invalid/modules.json"
        precondition(!store.applyPendingUpdate())
        store.configURLString = ConfigStore.defaultConfigURL
        try check(newer)
        store.updateMode = .auto
        newer.version += 1
        try check(newer)
        precondition(!store.applyPendingUpdate() && store.config.version == newer.version)
        precondition(SharedStorage.loadCachedConfig()?.version == newer.version)

        // 将缓存临时指向不存在的父目录，模拟存储错误。
        SharedStorage.cacheFileURL = cacheURL.appendingPathComponent("unwritable")
        newer.version += 1
        try check(newer)
        precondition(store.hasPendingUpdate && store.config.version < newer.version)
        SharedStorage.cacheFileURL = cacheURL
        precondition(store.applyPendingUpdate() && store.config.version == newer.version)
        precondition(store.config.pages[parcelIndex].parcelCode == "sample-A")

        try await checkOutbox(store)
        try await PrivateRemoteTests.run()
        try await PrivateWatchSetupTests.run()
        try await PrivateConnectionTests.run()
        try PrivateDocumentTests.run()
        try checkPrivateState()
        print("Configuration, ordering, daily state, tasks, parcels and offline outbox checks passed")
    }

    @MainActor
    private static func checkPrivateState() throws {
        defer { try? FileManager.default.removeItem(at: PrivateCache.url) }
        let defaults = SharedStorage.defaults
        let item = ParcelItem(id: "caseA", product: "test", location: "counter", code: "0012")
        LocalState.setPickedUp(true, item: item)
        precondition(LocalState.pendingChanges.isEmpty && LocalState.isPickedUp(item))
        var next = item
        next.code = "0013"
        precondition(!LocalState.isPickedUp(next))
        precondition(ParcelList.grouped([item, next]).count == 1)
        defaults.set(true, forKey: "personalSyncEnabled")
        LocalState.setPickedUp(false, item: item)
        let sent = LocalState.pendingChanges
        precondition(sent.count == 1 && !sent[0].done)
        let body = try WatchState.merging(sent, with: nil)
        let json = String(decoding: body, as: UTF8.self)
        precondition(!json.contains("0012") && !json.contains("counter"))
        LocalState.setPickedUp(true, item: item)
        LocalState.acknowledge(sent)
        precondition(LocalState.pendingChanges.count == 1 && LocalState.pendingChanges[0].done)
        let newBody = try WatchState.merging(LocalState.pendingChanges, with: body)
        let decoded = try JSONDecoder().decode(WatchState.self, from: newBody)
        precondition(decoded.entries.count == 1 && decoded.entries[0].done)
        LocalState.acknowledge(LocalState.pendingChanges)
        precondition(LocalState.pendingChanges.isEmpty)
        let names = PrivateDocuments.paths
        var files = Dictionary(uniqueKeysWithValues: names.map { ($0, Data("{}".utf8)) })
        files["parcels.json"] = try JSONEncoder().encode(["parcels": [item]])
        let hashes = Dictionary(uniqueKeysWithValues: names.map { ($0, "hash") })
        let incoming = PrivateDelta(repoID: 7, hashes: hashes, changed: files)
        let cache = try PrivateCache(delta: incoming, previous: nil)
        try cache.save()
        let restored = try PrivateCache.load()
        precondition(restored?.files == files)
        precondition(SharedStorage.currentConfig().page(type: "parcel")?.parcels == [item])
        precondition(SharedStorage.baseConfig().page(type: "parcel")?.parcels == nil)
        let empty = PrivateDelta(repoID: 7, hashes: [:], changed: [:])
        precondition((try? PrivateCache(delta: empty, previous: restored)) == nil)
        print("Private sync, retained cache, parcels and upload acknowledgement checks passed")
    }

    @MainActor
    private static func checkOutbox(_ store: ConfigStore) async throws {
        var visibility = "private"
        var status = 201
        var posts = 0
        let channel = ChannelService { request in
            if request.httpMethod == "POST" {
                posts += 1
                return (Data(), status)
            }
            let metadata = """
            {"id":123,"full_name":"example/assistant","private":true,"visibility":"\(visibility)","has_issues":true}
            """
            return (Data(metadata.utf8), 200)
        }
        let legacy = "[voice] queued"
        SharedStorage.defaults.set([legacy], forKey: "channelQueue")
        precondition(!LocalState.enqueue(action: "voice", payload: " "))
        precondition(LocalState.enqueue(action: "voice", payload: "new"))
        precondition(LocalState.enqueue(action: "voice", payload: "new"))
        precondition(LocalState.channelQueue == [legacy, "[voice] new"])
        do {
            _ = try await channel.verify(store: store)
            preconditionFailure("The config cannot select a destination")
        } catch ChannelService.Failure.settings {}
        store.privateRepo = "example/assistant"
        store.githubToken = "mock"
        let destination = try await channel.verify(store: store)
        visibility = "public"
        do {
            try await channel.send(record: legacy, verifiedRepo: destination, store: store)
            preconditionFailure("A public repository must never receive a post")
        } catch ChannelService.Failure.notPrivate {}
        precondition(posts == 0 && LocalState.channelQueue.first == legacy)
        visibility = "private"
        status = 403
        _ = try await channel.verify(store: store)
        do {
            try await channel.send(record: legacy, verifiedRepo: destination, store: store)
            preconditionFailure("A rejected item must stay queued")
        } catch ChannelService.Failure.refused {}
        precondition(posts == 1 && LocalState.channelQueue.first == legacy)
        status = 201
        _ = try await channel.verify(store: store)
        try await channel.send(record: legacy, verifiedRepo: destination, store: store)
        precondition(posts == 2 && LocalState.channelQueue == ["[voice] new"])
    }
}
