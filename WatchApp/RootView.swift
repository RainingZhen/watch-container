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

/// 在线布局经环境注入各页，内容留白和可见胶囊的距底距离分别控制。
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
    // 正文与胶囊的点击区分开，即使调高胶囊也不会盖住底排操作。
    var capsuleClearanceValue: CGFloat {
        max(CGFloat(resolvedCapsuleClearance), CGFloat(resolvedCapsuleBottomInset) + 24)
    }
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
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection = 0
    @State private var cookStepIndex = 0
    @FocusState private var crownFocused: Bool

    private var pages: [PageConfig] { store.orderedPages }
    private var currentType: String {
        pages.indices.contains(selection) ? pages[selection].type : ""
    }

    /// 待办交给原生 List 滚动。做饭转一步，其余页翻一页。
    private var crownCount: Int {
        switch currentType {
        case "todo": return 0
        case "cooking": return pages[selection].steps?.count ?? 0
        default: return pages.count
        }
    }

    /// 刻度直接读取当前页或步骤。滑动、点按和深链都不会留下过期的表冠位置。
    private var crownPosition: Binding<Double> {
        let cooking = currentType == "cooking"
        let position = cooking ? $cookStepIndex : $selection
        let count = crownCount
        return Binding(get: {
            // 原生滚动页无刻度，线上删页或删步骤时也不传入越界值。
            Double(min(position.wrappedValue, max(0, count - 1)))
        }, set: { value in
            // 切到另一种表冠模式后，忽略上一种模式尚未结束的回调。
            guard cooking == (currentType == "cooking"),
                  crownCount > 1, value.isFinite,
                  (0...Double(crownCount - 1)).contains(value) else { return }
            position.wrappedValue = Int(value.rounded())
        })
    }

    var body: some View {
        ZStack {
            FixedBackground()
            TabView(selection: $selection) {
                ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                    PageView(page: page, selection: $selection,
                             cookStepIndex: $cookStepIndex)
                        .ignoresSafeArea(.container, edges: .vertical)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        // 全屏排版，给系统时间和底部胶囊各留一次空间。
        .ignoresSafeArea(.container, edges: .vertical)
        // 固定的表冠焦点跟随胶囊，不重建 TabView。
        .overlay {
            PageIndicator(selection: $selection, count: pages.count)
                .focusable(crownCount > 1)
                .focused($crownFocused)
                .digitalCrownRotation(
                    detent: crownPosition, from: 0, through: Double(max(1, crownCount - 1)),
                    by: 1, sensitivity: .medium, isContinuous: false,
                    isHapticFeedbackEnabled: currentType == "cooking"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .environment(\.watchLayout, store.config.resolvedLayout)
        .onChange(of: pages.count) { _, count in
            selection = min(selection, max(0, count - 1))
        }
        .onChange(of: crownCount, initial: true) { _, count in
            if currentType == "cooking" {
                cookStepIndex = min(cookStepIndex, max(0, count - 1))
            }
            crownFocused = count > 1
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { crownFocused = crownCount > 1 }
        }
        .onChange(of: selection) { _, _ in
            WKInterfaceDevice.current().play(.click)
            crownFocused = crownCount > 1
        }
        #if targetEnvironment(simulator)
        .onChange(of: selection, initial: true) { _, index in
            if pages.indices.contains(index) {
                WatchPreview.record(pageID: pages[index].id)
            }
        }
        #endif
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
    @Environment(\.watchLayout) private var layout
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
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
        .scaleEffect(dragging ? 1.12 : 1, anchor: .bottom)
        .padding(.bottom, CGFloat(layout.resolvedCapsuleBottomInset))
        // 保留宽热区，纵向只响应正文下方的点按及快速拖动。
        .frame(width: 120, height: min(48, layout.capsuleClearanceValue), alignment: .bottom)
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
