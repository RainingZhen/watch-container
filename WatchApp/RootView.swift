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

/// 布局参数经环境注入各页：来自在线配置 layout 段，
/// 无 layout 时全是默认值（胶囊留白 50 = 热区 44 + 距底 6），视觉与修复版一致。
private struct WatchLayoutKey: EnvironmentKey {
    static let defaultValue = LayoutConfig()
}

extension EnvironmentValues {
    var watchLayout: LayoutConfig {
        get { self[WatchLayoutKey.self] }
        set { self[WatchLayoutKey.self] = newValue }
    }
}

extension LayoutConfig {
    /// 正文字体：基准字号 × fontScale
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size * CGFloat(resolvedFontScale), weight: weight)
    }
    /// 标题字体：基准字号 × fontScale × titleScale
    func titleFont(_ size: CGFloat = 17, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size * CGFloat(resolvedFontScale * resolvedTitleScale),
                weight: weight)
    }
    var spacingValue: CGFloat { CGFloat(resolvedSpacing) }
    var capsuleClearanceValue: CGFloat { CGFloat(resolvedCapsuleClearance) }
    func radius(_ fallback: CGFloat) -> CGFloat {
        CGFloat(cornerRadius(default: Double(fallback)))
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

    private var content: some View {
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
        }
        // 胶囊挂在根视图 overlay 上：位置固定、水平居中，
        // 不随页面滑动/滚动，在所有页面位置一致。
        // 不 ignoresSafeArea，距安全区底部留 4pt，不被表框圆角裁切。
        .overlay(alignment: .bottom) {
            PageIndicator(selection: $selection, count: pages.count)
                .padding(.bottom, 4)
        }
        .environment(\.watchLayout, store.config.resolvedLayout)
    }

    var body: some View {
        // 表冠分工（修切页混乱）：普通页不挂表冠 handler，
        // 表冠走系统原生页内滚动（ScrollView/List），切页靠左右滑动+胶囊；
        // 只有做饭页挂 detent 表冠走步骤。之前根视图 handler 与
        // 各页 ScrollView 同时响应，一转表冠又滚内容又切页。
        Group {
            if currentType == "cooking" {
                content
                    .focusable(true)
                    .focused($crownFocused)
                    .digitalCrownRotation($crownValue, from: -100, through: 100, by: 1,
                                          sensitivity: .medium, isContinuous: false)
                    .onChange(of: crownValue) { old, new in
                        let delta = Int((new - old).rounded())
                        guard delta != 0 else { return }
                        cookStepIndex = max(0, cookStepIndex + delta)
                    }
            } else {
                content
            }
        }
        .onChange(of: selection) { _, _ in
            WKInterfaceDevice.current().play(.click)
            if currentType == "cooking" { crownFocused = true }
        }
        .onAppear {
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
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(i == activeDot ? 1 : 0.45))
                    .frame(width: 6, height: 6)
                    .scaleEffect(i == activeDot ? 1.4 : 1)
                    .animation(.easeOut(duration: 0.15), value: activeDot)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
        .scaleEffect(dragging ? 1.12 : 1)
        // 点击热区放大到 120×44（视觉胶囊不变），整块可点可拖；
        // 高优先级手势，不被 TabView 分页滑动吞掉。
        .frame(width: 120, height: 44)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !dragging {
                        dragging = true
                        startSelection = selection
                    }
                    let dx = value.translation.width
                    dragDirection = dx > 4 ? 1 : (dx < -4 ? -1 : 0)
                    // 拖动逐页：每约 26pt 一页，跨页震动由 selection 变化触发
                    let target = startSelection + Int((dx / 26).rounded())
                    selection = min(max(0, target), max(0, count - 1))
                }
                .onEnded { value in
                    let dx = abs(value.translation.width)
                    let dy = abs(value.translation.height)
                    dragging = false
                    dragDirection = 0 // 松手实心点回中
                    if dx < 6 && dy < 10 {
                        // 小位移 = 点按，回负一屏
                        if selection == 0 {
                            WKInterfaceDevice.current().play(.click)
                        } else {
                            withAnimation(.easeOut(duration: 0.2)) { selection = 0 }
                        }
                    }
                }
        )
    }
}

/// 页面顺序编辑：负一屏固定第一，其余拖动排序。
struct PageOrderView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss
    @State private var rest: [PageConfig] = []

    var body: some View {
        // 标题压成一行、说明去掉，列表占满剩余高度，行高紧凑多露几行。
        VStack(spacing: 4) {
            HStack {
                Text("页面顺序").font(layout.font(13, .bold))
                Spacer()
                Button("完成") {
                    store.savePageOrder(rest.map(\.id))
                    WKInterfaceDevice.current().play(.success)
                    dismiss()
                }
                .font(layout.font(13, .bold))
                .buttonStyle(PressableStyle())
                .tint(Color(red: 0.35, green: 0.34, blue: 0.84))
            }
            .padding(.horizontal, 6)
            List {
                if let glance = store.config.pages.first(where: { $0.type == "glance" }) {
                    Label("\(glance.title)（固定）", systemImage: "pin.fill")
                        .font(layout.font(13))
                        .foregroundStyle(.secondary)
                        .listRowInsets(EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6))
                }
                ForEach(Array(rest.enumerated()), id: \.element.id) { index, page in
                    HStack(spacing: 4) {
                        Label(page.title, systemImage: page.symbolName)
                            .font(layout.font(13))
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 2)
                        Button { move(index, -1) } label: {
                            Image(systemName: "chevron.up")
                                .frame(width: 26, height: 26)
                                .contentShape(Rectangle())
                        }
                        .disabled(index == 0)
                        Button { move(index, 1) } label: {
                            Image(systemName: "chevron.down")
                                .frame(width: 26, height: 26)
                                .contentShape(Rectangle())
                        }
                        .disabled(index == rest.count - 1)
                    }
                    .listRowInsets(EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6))
                }
            }
            .listStyle(.plain)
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
    @Environment(\.watchLayout) private var layout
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
                    .font(layout.font(11)).foregroundStyle(.secondary)
                Button(store.isChecking ? "检查中…" : "检查更新") {
                    Task { await store.checkForUpdate(manual: true) }
                }
                if let pending = store.pendingConfig {
                    Text("新版本 v\(pending.version)：\(pending.changelog ?? "")")
                        .font(layout.font(13))
                    Button("更新到 v\(pending.version)") {
                        store.applyPendingUpdate()
                        WKInterfaceDevice.current().play(.success)
                    }
                    .tint(.green)
                }
                if !store.statusText.isEmpty {
                    Text(store.statusText)
                        .font(layout.font(11)).foregroundStyle(.secondary)
                }
                Text("当前版本 v\(store.config.version)")
                    .font(layout.font(11)).foregroundStyle(.secondary)
            }
            Section("配置地址") {
                TextField("modules.json 的 URL", text: $store.configURLString)
                    .font(layout.font(13))
            }
            Section("双向通道") {
                SecureField("GitHub token（自己填）", text: $store.githubToken)
                    .font(layout.font(13))
                Text("按钮动作和语音经 GitHub Issue 发给 Muse。没填 token 时先存本地队列。")
                    .font(layout.font(11)).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("设置")
    }
}
