import SwiftUI

struct ContentView: View {
    @AppStorage("configURLMemo") private var configURLMemo = ConfigStore.defaultConfigURL
    @Environment(\.scenePhase) private var phase
    @StateObject private var setup = PhoneSetup()
    @FocusState private var editing: Bool

    private var personalSync: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: setup.linked ? "checkmark.circle.fill" : "applewatch")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(setup.linked ? Color.green : Color.indigo)
                    .frame(width: 46, height: 52)
                    .background(Color.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(setup.linked ? "手表已授权" : "授权给 Apple Watch").font(.headline)
                    Text(ConfigStore.syncRepository).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            if !setup.linked {
                Label(setup.availability, systemImage: setup.reachable ? "checkmark.circle" : "info.circle")
                    .font(.subheadline).foregroundStyle(setup.reachable ? Color.green : Color.secondary)
                SecureField("在这里粘贴专用 GitHub 令牌", text: $setup.input)
                    .privacySensitive()
                    .focused($editing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .disabled(setup.running)
                if !setup.input.isEmpty && WatchSetup.cleaned(setup.input) == nil {
                    Text("请粘贴完整令牌，不要包含空格或换行。").font(.footnote).foregroundStyle(.orange)
                }
                Button {
                    editing = false
                    setup.start()
                } label: {
                    HStack {
                        if setup.running { ProgressView() }
                        Text(setup.running ? "正在连接…" : "发送到手表并连接").fontWeight(.semibold)
                    }.frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!setup.canSend)
            }
            if !setup.progress.isEmpty {
                Text(setup.progress).font(.subheadline)
                    .foregroundStyle(setup.linked ? Color.green : Color.primary)
            }
            if setup.linked {
                Button("刷新手表连接状态") { setup.queryConnection() }
                    .disabled(!setup.reachable)
            }
        } header: {
            Text("个人同步")
        } footer: {
            Text("仅首次授权需要打开手机。验证成功后，令牌保存在手表钥匙串，手表会独立更新。")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                personalSync
                Section("Apple Watch") {
                    Label("在手表打开 Assistant", systemImage: "applewatch")
                        .font(.headline)
                    Text("首页是高铁抢票倒计时。向右滑动打开总览，向左滑动或转动表冠浏览其他页面。轻点底部胶囊回首页，按住拖动快速选页。")
                    Text("点开做饭或待办后，表冠切换到步骤或列表。关闭详情就能继续翻页。")
                }
                Section("表盘入口") {
                    Text("长按支持复杂功能的表盘，轻点「编辑」，为一个位置选取 Assistant 的「打开 Assistant」。也可以在智能叠放里添加。")
                }
                Section("配置地址备忘") {
                    TextField("modules.json 的网址", text: $configURLMemo)
                        .font(.footnote).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Text("仅保存在这部 iPhone。请在手表首页右滑进入「设置」填写实际配置地址。在线配置可更新已有页面的内容和布局，新增功能需安装新版。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("请勿将取件码、位置或私人消息写入公开配置。")
                        .font(.footnote)
                }
            }.navigationTitle("Assistant")
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: phase, initial: true) { _, phase in
                    setup.update(active: phase == .active, background: phase == .background)
                }
        }
    }
}
