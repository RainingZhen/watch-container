import SwiftUI
import WatchKit

/// 固定背景：紫色光晕渐变不动，内容在上面滑；彩绘页自带全幅图覆盖。
struct FixedBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.08, blue: 0.16),
                         Color(red: 0.04, green: 0.04, blue: 0.08)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [Color(red: 0.35, green: 0.34, blue: 0.84).opacity(0.5), .clear],
                center: UnitPoint(x: 0.85, y: -0.05),
                startRadius: 0, endRadius: 190)
        }
        .ignoresSafeArea()
    }
}

/// 按钮按压缩放样式（所有按钮统一反馈）。
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RootView: View {
    @EnvironmentObject var store: ConfigStore
    @State private var selection = 0
    @State private var crownValue = 0.0
    @State private var cookStepIndex = 0
    @FocusState private var crownFocused: Bool

    private var pages: [PageConfig] { store.orderedPages }
    private var currentType: String {
        pages.indices.contains(selection) ? pages[selection].type : ""
    }

    var body: some View {
        ZStack {
            FixedBackground()
            TabView(selection: $selection) {
                ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                    PageView(page: page, selection: $selection,
                             cookStepIndex: $cookStepIndex)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            VStack {
                Spacer()
                PageIndicator(selection: $selection, count: pages.count)
                    .padding(.bottom, 2)
            }
        }
        .focusable(true)
        .focused($crownFocused)
        .digitalCrownRotation($crownValue, from: -100, through: 100, by: 1,
                              sensitivity: .medium, isContinuous: false)
        .onChange(of: crownValue) { old, new in
            let delta = Int((new - old).rounded())
            guard delta != 0 else { return }
            if currentType == "cooking" {
                // 做饭页表冠走步骤，不切页。
                cookStepIndex = max(0, cookStepIndex + delta)
            } else {
                selection = min(max(0, selection + delta), max(0, pages.count - 1))
            }
        }
        .onChange(of: selection) { _, _ in
            WKInterfaceDevice.current().play(.click)
        }
        .onAppear {
            crownFocused = true
            if let pending = UserDefaults.standard.string(forKey: "pendingPageId"),
               let index = pages.firstIndex(where: { $0.id == pending }) {
                selection = index
                UserDefaults.standard.removeObject(forKey: "pendingPageId")
            }
        }
        .onOpenURL { url in
            // 小组件深链 watchcontainer://page/<id>
            guard url.host == "page",
                  let id = url.pathComponents.dropFirst().first,
                  let index = pages.firstIndex(where: { $0.id == id })
            else { return }
            selection = index
        }
    }
}

/// 底部三点毛玻璃胶囊：往右拖右点实心、往左拖左点实心，松手回中；
/// 点击回负一屏；拖动逐页切换（每约 26pt 一页）。
struct PageIndicator: View {
    @Binding var selection: Int
    let count: Int
    @State private var dragDirection = 0 // -1 左 / 0 中 / 1 右
    @State private var startSelection = 0
    @State private var dragging = false

    private var activeDot: Int {
        if dragging { return dragDirection + 1 }
        if selection <= 0 { return 0 }
        if selection >= count - 1 { return 2 }
        return 1
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(i == activeDot ? 1 : 0.45))
                    .frame(width: 7, height: 7)
                    .scaleEffect(i == activeDot ? 1.4 : 1)
                    .animation(.easeOut(duration: 0.15), value: activeDot)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
        .scaleEffect(dragging ? 1.12 : 1)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !dragging {
                        dragging = true
                        startSelection = selection
                    }
                    let dx = value.translation.width
                    dragDirection = dx > 4 ? 1 : (dx < -4 ? -1 : 0)
                    let target = startSelection + Int((dx / 26).rounded())
                    selection = min(max(0, target), max(0, count - 1))
                }
                .onEnded { value in
                    let dx = abs(value.translation.width)
                    dragging = false
                    dragDirection = 0
                    if dx < 6 { selection = 0 } // 点击回负一屏
                }
        )
    }
}

/// 页面顺序编辑：负一屏固定第一，其余拖动排序。
struct PageOrderView: View {
    @EnvironmentObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss
    @State private var rest: [PageConfig] = []

    var body: some View {
        VStack(spacing: 8) {
            Text("页面顺序").font(.headline)
            Text("上下按钮排序，负一屏固定第一")
                .font(.caption2).foregroundStyle(.secondary)
            List {
                if let glance = store.config.pages.first(where: { $0.type == "glance" }) {
                    Label("\(glance.title)（固定）", systemImage: "pin.fill")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(rest.enumerated()), id: \.element.id) { index, page in
                    HStack {
                        Label(page.title, systemImage: page.symbolName)
                        Spacer()
                        Button { move(index, -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(index == 0)
                        Button { move(index, 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(index == rest.count - 1)
                    }
                }
            }
            Button("完成") {
                store.savePageOrder(rest.map(\.id))
                WKInterfaceDevice.current().play(.success)
                dismiss()
            }
            .buttonStyle(PressableStyle())
            .tint(Color(red: 0.35, green: 0.34, blue: 0.84))
        }
        .onAppear {
            rest = store.orderedPages.filter { $0.type != "glance" }
        }
    }

    private func move(_ index: Int, _ delta: Int) {
        let target = index + delta
        guard rest.indices.contains(index), rest.indices.contains(target) else { return }
        rest.swapAt(index, target)
        WKInterfaceDevice.current().play(.click)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Form {
            Section("在线更新") {
                Picker("更新模式", selection: $store.updateMode) {
                    ForEach(UpdateMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                Text("混合：数据自动同步，页面结构变化等你确认")
                    .font(.caption2).foregroundStyle(.secondary)
                Button(store.isChecking ? "检查中…" : "检查更新") {
                    Task { await store.checkForUpdate(manual: true) }
                }
                if let pending = store.pendingConfig {
                    Text("新版本 v\(pending.version)：\(pending.changelog ?? "")")
                        .font(.footnote)
                    Button("更新到 v\(pending.version)") {
                        store.applyPendingUpdate()
                        WKInterfaceDevice.current().play(.success)
                    }
                    .tint(.green)
                }
                if !store.statusText.isEmpty {
                    Text(store.statusText)
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text("当前版本 v\(store.config.version)")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Section("配置地址") {
                TextField("modules.json 的 URL", text: $store.configURLString)
                    .font(.footnote)
            }
            Section("双向通道") {
                SecureField("GitHub token（自己填）", text: $store.githubToken)
                    .font(.footnote)
                Text("按钮动作和语音经 GitHub Issue 发给 Muse。没填 token 时先存本地队列。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("设置")
    }
}
