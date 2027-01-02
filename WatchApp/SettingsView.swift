import SwiftUI
import WatchKit

struct SettingsView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject private var store: ConfigStore
    @State private var syncInput = ""
    @State private var choosingToken = false

    var body: some View {
        Form {
            Section("个人同步") {
                Text(ConfigStore.syncRepository).font(layout.font(11)).foregroundStyle(.secondary)
                if !store.syncStatus.isEmpty {
                    Text(store.syncStatus).font(layout.font(12))
                }
                if !store.syncConnected || choosingToken {
                    if !store.syncConnected {
                        Label("用 iPhone 授权", systemImage: "iphone")
                            .font(layout.font(14, .semibold))
                        Text("保持手表亮屏，打开手机上的 Assistant，粘贴令牌并发送。")
                            .font(layout.font(12)).foregroundStyle(.secondary)
                    }
                    SecureField("专用 GitHub 令牌", text: $syncInput)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .privacySensitive()
                    Text("只授权这个私库的内容读写。自动同步清单及勾选状态，语音仍需逐条确认。")
                        .font(layout.font(11)).foregroundStyle(.secondary)
                    Button(store.isChecking ? "请稍候…" : "连接并同步") {
                        let input = syncInput
                        syncInput = ""
                        Task {
                            let result = await store.connectSync(input)
                            if result == .connected || result == .pendingWrites { choosingToken = false }
                        }
                    }
                    .disabled(store.isChecking || syncInput.isEmpty)
                } else {
                    Button("更换令牌") { choosingToken = true }
                    Button("断开并保留缓存") { store.disconnectSync() }.disabled(store.isChecking)
                }
            }
            Section("在线配置 v\(store.config.version)") {
                Picker("更新模式", selection: $store.updateMode) {
                    ForEach(UpdateMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }
                Text("混合模式会自动同步内容，改动页面结构前先询问。")
                    .font(layout.font(11)).foregroundStyle(.secondary)
                Button(store.isChecking ? "检查中…" : "检查更新") {
                    Task { await store.checkForUpdate(manual: true) }
                }.disabled(store.isChecking)
                if let pending = store.pendingConfig {
                    Text(pending.changelog ?? "").font(layout.font(12))
                    Button("应用 v\(pending.version)") {
                        if store.applyPendingUpdate() { WKInterfaceDevice.current().play(.success) }
                    }.tint(.green).disabled(store.isChecking)
                }
                if !store.statusText.isEmpty { Text(store.statusText).font(layout.font(12)) }
            }
            Section("配置地址") {
                TextField("modules.json 的网址", text: $store.configURLString)
                    .font(layout.font(12))
                Text("请勿将取件码等个人内容填入公开配置。").font(layout.font(11))
            }
            Section("本地发件箱") {
                NavigationLink("查看消息") { OutboxView() }
                Text("可选填自己的私有 GitHub 仓库。仅当你逐条确认时，才会创建一条 Issue。")
                    .font(layout.font(11)).foregroundStyle(.secondary)
                TextField("所有者/仓库名", text: $store.privateRepo).font(layout.font(12))
                SecureField("GitHub 访问令牌", text: $store.githubToken).font(layout.font(12))
            }
        }.navigationTitle("设置")
    }
}

struct OutboxView: View {
    @EnvironmentObject private var store: ConfigStore
    @Environment(\.scenePhase) private var phase
    @State private var records: [String] = []
    @State private var notice = ""
    @State private var busy = false
    @State private var confirmation: Confirmation?

    private struct Confirmation: Identifiable {
        let id = UUID()
        let record: String
        let repo: String?
    }

    var body: some View {
        List {
            if !notice.isEmpty { Text(notice).font(.footnote).foregroundStyle(.mint) }
            if records.isEmpty {
                Label("没有待发消息", systemImage: "tray")
            } else {
                ForEach(Array(records.enumerated()), id: \.offset) { _, record in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(record).font(.footnote).privacySensitive().fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("发送") { verify(record) }.tint(.mint)
                            Button("移除", role: .destructive) {
                                confirmation = Confirmation(record: record, repo: nil)
                            }
                        }
                        .buttonStyle(.bordered).disabled(busy)
                    }
                }
                Text("仅可发送到设置中指定的私有仓库。").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("发件箱")
        .onChange(of: phase, initial: true) { _, _ in records = LocalState.channelQueue }
        .alert(item: $confirmation) { item in
            if let repo = item.repo {
                return Alert(title: Text("发到 \(repo)？"), message: Text(item.record),
                             primaryButton: .default(Text("确认发送")) { send(item.record, repo) },
                             secondaryButton: .cancel(Text("取消")))
            }
            return Alert(title: Text("移除此条消息？"), message: Text(item.record),
                         primaryButton: .destructive(Text("移除")) {
                             LocalState.discard(record: item.record)
                             records = LocalState.channelQueue
                             notice = "已移除"
                         }, secondaryButton: .cancel(Text("取消")))
        }
    }

    private func verify(_ record: String) {
        guard !busy else { return }
        busy = true
        notice = "核对私有仓库…"
        Task { @MainActor in
            defer { busy = false }
            do {
                let name = try await ChannelService.shared.verify(store: store)
                notice = ""
                confirmation = Confirmation(record: record, repo: name)
            } catch { notice = error.localizedDescription }
        }
    }

    private func send(_ record: String, _ repo: String) {
        guard !busy else { return }
        busy = true
        notice = "发送中…"
        Task { @MainActor in
            defer { busy = false; records = LocalState.channelQueue }
            do {
                try await ChannelService.shared.send(record: record, verifiedRepo: repo, store: store)
                notice = "已在私有仓库创建 Issue"
                WKInterfaceDevice.current().play(.success)
            } catch { notice = error.localizedDescription }
        }
    }
}
