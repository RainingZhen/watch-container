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

private enum Panel: Identifiable, Equatable {
    case order, settings, detail(String)
    var id: String {
        switch self {
        case .order: return "order"
        case .settings: return "settings"
        case .detail(let id): return "detail-" + id
        }
    }
}

private struct Pan {
    var axis = WatchPaging.Axis.undecided
    var x: CGFloat = 0
}

struct RootView: View {
    @EnvironmentObject private var store: ConfigStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("pendingPageId") private var pending: String?
    @State private var selectedID = "rail-ticket"
    @State private var showingGlance = false
    @State private var panel: Panel?
    @State private var scrubbing = false
    @FocusState private var crownFocused: Bool
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.3, dampingFraction: 0.94)))
    private var pan = Pan()

    private var pages: [PageConfig] { store.orderedPages.filter { $0.type != "glance" } }
    private var index: Int { pages.firstIndex { $0.id == selectedID } ?? 0 }
    private var crownEnabled: Bool { panel == nil && phase == .active && !pages.isEmpty }
    private var canBrowse: Bool { crownEnabled && !showingGlance }
    private var spring: Animation? {
        reduceMotion ? nil : .spring(response: 0.29, dampingFraction: 0.93)
    }

    private func go(_ target: Int, animated: Bool = true, feedback: Bool = true) {
        guard pages.indices.contains(target) else { return }
        let changed = showingGlance || target != index
        withAnimation(animated ? spring : nil) {
            selectedID = pages[target].id
            showingGlance = false
        }
        if feedback && changed { WKInterfaceDevice.current().play(.click) }
    }

    private var crown: Binding<Double> {
        Binding(get: { showingGlance ? -1 : Double(index) }, set: { value in
            guard crownEnabled, !scrubbing, pan.axis == .undecided,
                  let target = WatchPaging.detent(value, in: -1...(pages.count - 1)) else { return }
            let current = showingGlance ? -1 : index
            guard current != target else { return }
            if target == -1 {
                setGlance(true)
            } else {
                go(target, animated: abs(target - current) == 1)
            }
        })
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .updating($pan) { value, state, transaction in
                guard panel == nil, !scrubbing else { return }
                transaction.animation = nil
                let dx = value.translation.width
                state.axis = WatchPaging.lock(state.axis, x: dx, y: value.translation.height, threshold: 5)
                if state.axis == .horizontal { state.x = min(width, max(-width, dx)) }
            }
            .onEnded { value in
                let dx = value.translation.width
                guard panel == nil, !scrubbing,
                      WatchPaging.lock(pan.axis, x: dx, y: value.translation.height, threshold: 5) == .horizontal,
                      WatchPaging.commits(dx, projected: value.predictedEndTranslation.width, width: width)
                else { return }
                if showingGlance {
                    if dx < 0 { setGlance(false) }
                } else if index == 0 && dx > 0 {
                    setGlance(true)
                } else {
                    go(WatchPaging.advance(index, by: dx < 0 ? 1 : -1, count: pages.count))
                }
            }
    }

    private func setGlance(_ show: Bool) {
        guard showingGlance != show else { return }
        withAnimation(spring) {
            if show { selectedID = "rail-ticket" }
            showingGlance = show
        }
        WKInterfaceDevice.current().play(.click)
    }

    private func route(_ id: String) {
        guard let page = store.config.page(id: id) else { return }
        panel = nil
        scrubbing = false
        if page.type == "glance" {
            selectedID = "rail-ticket"
            showingGlance = true
        } else {
            showingGlance = false
            selectedID = id
        }
    }

    private func handlePending() {
        guard let id = pending else { return }
        pending = nil
        route(id)
    }

    private var targets: [String] {
        store.config.pages.filter { $0.type == "countdown" }.map { "\($0.id)|\($0.targetDate ?? "")" }
    }

    var body: some View {
        GeometryReader { proxy in
            browser(proxy.size)
        }
        .ignoresSafeArea(.container, edges: .vertical)
        .sheet(item: $panel) { modal in
            switch modal {
            case .order: PageOrderView()
            case .settings: NavigationStack { SettingsView() }
            case .detail(let id):
                if let page = store.config.page(id: id) {
                    if page.type == "todo" { TodoView(page: page) }
                    if page.type == "cooking" { CookingView(page: page) }
                }
            }
        }
        .environment(\.watchLayout, store.config.resolvedLayout)
        .task(id: targets) { await RailReminders.reconcile(pages: store.config.pages) }
        .onChange(of: store.config.structureSignature) { _, _ in
            if case .detail = panel { panel = nil }
            if !pages.contains(where: { $0.id == selectedID }) { route("rail-ticket") }
        }
        .onChange(of: crownEnabled, initial: true) { _, active in
            crownFocused = active
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active { handlePending() }
        }
        .onChange(of: pending, initial: true) { _, _ in handlePending() }
        .onOpenURL { url in
            guard url.scheme == "watchcontainer" else { return }
            pending = nil
            if url.host == "home" { route("rail-ticket") }
            else if url.host == "page", let id = url.pathComponents.dropFirst().first { route(id) }
        }
        #if targetEnvironment(simulator)
        .task { await preview() }
        #endif
    }

    private func glanceProgress(width: CGFloat) -> CGFloat {
        #if targetEnvironment(simulator)
        // 预览时固定手势位置，使用和真机一样的图层、透明度、偏移及裁切。
        if showingGlance && WatchPreview.scene == "glance-mid" { return 0.5 }
        #endif
        return min(1, max(0, (showingGlance ? 1 : 0) + pan.x / width))
    }

    @ViewBuilder
    private func browser(_ size: CGSize) -> some View {
        let width = max(size.width, 1)
        let pulling = index == 0 && (showingGlance || pan.x > 0)
        let progress = pulling ? glanceProgress(width: width) : 0
        // 首页的文字和页码先隐去，避免和滑入的总览信息叠在一起。
        let backdrop = min(1, Double(progress) * 5)
        let atEnd = index == pages.count - 1 && pan.x < 0
        let shift = pulling || reduceMotion ? 0 : pan.x * (atEnd ? 0.15 : 1)
        ZStack(alignment: .leading) {
            FixedBackground()
            pageStack(size: size, shift: shift, covered: progress > 0)
                .allowsHitTesting(!showingGlance && pan.axis != .horizontal)
                .accessibilityHidden(showingGlance)
        }
        .frame(width: width, height: size.height)
        .contentShape(Rectangle())
        .clipped()
        .overlay {
            // 背景在原位渐变，只有总览内容跟手移动。独立覆盖安全区，保留普通页既有尺寸。
            if index == 0 {
                GeometryReader { screen in
                    ZStack {
                        GlanceWallpaper(imageName: store.config.page(id: "rail-ticket")?.image)
                            .opacity(backdrop)
                            .allowsHitTesting(false)
                        GlanceView(jump: { id in
                            guard let target = pages.firstIndex(where: { $0.id == id }) else { return }
                            go(target, animated: false)
                        }, order: { panel = .order }, settings: { panel = .settings })
                            .frame(width: screen.size.width, height: screen.size.height)
                            .offset(x: reduceMotion ? 0 : (progress - 1) * screen.size.width)
                            .opacity(reduceMotion ? Double(progress) : backdrop)
                            .accessibilityAction(.escape) { setGlance(false) }
                    }
                    .frame(width: screen.size.width, height: screen.size.height)
                    .clipped()
                    .contentShape(Rectangle())
                }
                .ignoresSafeArea(.container)
                .allowsHitTesting(showingGlance && pan.axis != .horizontal)
                .accessibilityHidden(!showingGlance)
                .transition(.identity)
            }
        }
        .simultaneousGesture(drag(width: width))
        .overlay(alignment: .bottom) {
            PageIndicator(index: index, count: pages.count, screenWidth: width,
                          position: CGFloat(index) - shift / width, scrubbing: $scrubbing,
                          select: { target, animate in go(target, animated: animate) })
                .opacity(1 - backdrop)
                .allowsHitTesting(canBrowse && pan.axis == .undecided)
                .accessibilityHidden(showingGlance)
                .accessibilityAction(named: "打开总览") {
                    setGlance(true)
                }
        }
        // 表冠属于整个浏览区域。总览隐藏胶囊时仍保留同一个表冠焦点。
        .focusable(crownEnabled)
        .focused($crownFocused)
        .digitalCrownRotation(detent: crown, from: -1, through: Double(max(0, pages.count - 1)),
                              by: 1, sensitivity: .low, isContinuous: false,
                              isHapticFeedbackEnabled: false)
    }

    private func pageStack(size: CGSize, shift: CGFloat, covered: Bool) -> some View {
        let center = index
        let all = pages
        return ZStack {
            ForEach(Array(all.enumerated()), id: \.element.id) { i, page in
                if abs(i - center) <= 1 {
                    PageView(page: page, isVisible: i == center && !covered && panel == nil) {
                        if canBrowse && page.id == selectedID { panel = .detail(page.id) }
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .allowsHitTesting(i == center)
                    .accessibilityHidden(i != center)
                    .offset(x: CGFloat(i - center) * size.width + shift)
                    .transition(.identity)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    #if targetEnvironment(simulator)
    @MainActor private func preview() async {
        guard let requested = WatchPreview.pageID else { return }
        handlePending()
        let scene = WatchPreview.scene
        guard (showingGlance ? store.config.page(type: "glance")?.id : selectedID) == requested else { return }
        if scene == "order" { panel = .order }
        if scene == "setup" { panel = .settings }
        if scene == "cooking-detail" || scene == "todo-detail" { panel = .detail(selectedID) }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        let active = showingGlance ? store.config.page(type: "glance")?.id : selectedID
        if active == requested { WatchPreview.record(pageID: scene ?? requested) }
    }
    #endif
}

private struct PageIndicator: View {
    @Environment(\.watchLayout) private var layout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let index: Int
    let count: Int
    let screenWidth: CGFloat
    let position: CGFloat
    @Binding var scrubbing: Bool
    let select: (Int, Bool) -> Void
    @State private var startIndex: Int?
    @State private var axis = WatchPaging.Axis.undecided
    @State private var cursor: CGFloat?
    @State private var startedAt: Date?
    @State private var held = false
    @GestureState private var pressed = false

    private var expanded: Bool {
        #if targetEnvironment(simulator)
        if WatchPreview.scene == "scrub" { return true }
        #endif
        return scrubbing && (axis == .horizontal || (held && axis == .undecided))
    }

    var body: some View {
        let spacing: CGFloat = min(14, (screenWidth - 50) / CGFloat(max(1, count - 1)))
        let dots = WatchPaging.compactDots(index: index, position: position, count: count)
        let track = expanded ? spacing * CGFloat(max(0, count - 1)) : (dots.last?.x ?? 0)
        ZStack {
            if expanded {
                ForEach(0..<count, id: \.self) { i in
                    Circle().fill(.white.opacity(0.46))
                        .frame(width: 5, height: 5)
                        .frame(width: 10, height: 12)
                        .offset(x: CGFloat(i) * spacing - track / 2)
                        .transition(.identity)
                }
                Circle().fill(.white)
                    .frame(width: 10, height: 10)
                    .offset(x: max(0, min(CGFloat(count - 1), cursor ?? position)) * spacing - track / 2)
                    .transition(.identity)
            } else {
                ForEach(Array(dots.enumerated()), id: \.offset) { _, dot in
                    Circle()
                        .fill(Color.white.opacity(0.44 + 0.56 * Double(dot.highlight)))
                        .frame(width: 5 + 2 * dot.highlight, height: 5 + 2 * dot.highlight)
                        .frame(width: 10, height: 12)
                        .offset(x: dot.x - track / 2)
                        .transition(.identity)
                }
            }
        }
        .frame(width: 10 + track, height: expanded ? 27 : 18)
        .padding(.horizontal, expanded ? 10 : 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.26), lineWidth: 0.7))
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.87), value: expanded)
        .padding(.bottom, CGFloat(layout.resolvedCapsuleBottomInset))
        .frame(width: min(screenWidth, 112), height: min(46, layout.capsuleClearanceValue), alignment: .bottom)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($pressed) { _, active, _ in active = true }
            .onChanged { value in
                if startIndex == nil {
                    // 按住时先让表冠让出控制权，轻点无需展开整条页码。
                    scrubbing = true
                    startIndex = index
                    startedAt = value.time
                }
                let dx = value.translation.width
                let direction = WatchPaging.lock(axis, x: dx, y: value.translation.height, threshold: 6)
                axis = direction
                guard direction == .horizontal else { return }
                let next = WatchPaging.scrub(index: startIndex ?? index, delta: dx,
                                             startX: value.startLocation.x, width: screenWidth, count: count)
                cursor = next
                if Int(next.rounded()) != index { select(Int(next.rounded()), false) }
            }
            .onEnded { value in
                let isTap = !held && WatchPaging.isTap(axis: axis, dx: value.translation.width,
                                                dy: value.translation.height,
                                                duration: startedAt.map { value.time.timeIntervalSince($0) } ?? 1)
                reset()
                if isTap { select(0, index == 1) }
            })
        .task(id: pressed) {
            guard pressed else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            if startIndex != nil && axis == .undecided { held = true }
        }
        .onChange(of: pressed) { _, down in if !down { reset() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("页码，轻点回首页")
        .accessibilityValue("第 \(index + 1) 页，共 \(count) 页")
        .accessibilityAction { select(0, false) }
        .accessibilityAdjustableAction { direction in
            select(WatchPaging.advance(index, by: direction == .increment ? 1 : -1, count: count), true)
        }
    }

    private func reset() {
        held = false
        axis = .undecided
        cursor = nil
        startedAt = nil
        startIndex = nil
        scrubbing = false
    }
}
