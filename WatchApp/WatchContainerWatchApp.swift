import SwiftUI

@main
struct WatchContainerWatchApp: App {
    @StateObject private var store = ConfigStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task { await store.checkForUpdate(manual: false) }
        }
    }
}
