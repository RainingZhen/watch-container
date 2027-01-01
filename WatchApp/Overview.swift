import SwiftUI
import WatchKit

/// 只使用首页画作，不把标题、按钮或页码一起模糊到背景里。
struct GlanceWallpaper: View {
    @Environment(\.accessibilityReduceTransparency) private var solid
    let imageName: String?

    var body: some View {
        GeometryReader { screen in
            ZStack {
                Color(red: 0.09, green: 0.09, blue: 0.18)
                if let imageName, !solid {
                    Image(imageName).resizable().scaledToFill()
                        .frame(width: screen.size.width, height: screen.size.height)
                        .clipped()
                        .blur(radius: 13, opaque: true)
                    LinearGradient(colors: [.black.opacity(0.28), .black.opacity(0.42), .black.opacity(0.64)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: screen.size.width, height: screen.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

struct GlanceView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject private var store: ConfigStore
    let jump: (String) -> Void
    let order: () -> Void
    let settings: () -> Void

    private func chineseDate(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let weekday = calendar.component(.weekday, from: date)
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        return "\(month)月\(day)日 周\(names[weekday - 1])"
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: min(9, layout.spacingValue)) {
                Text(chineseDate(now)).font(layout.titleFont(14, .semibold))
                    .minimumScaleFactor(0.7).lineLimit(1)
                    .padding(.leading, 14).padding(.trailing, 50).frame(minHeight: 22)
                if let todo = store.config.page(type: "todo") {
                    todoCard(todo)
                }
                HStack(spacing: min(7, layout.spacingValue)) {
                    if let skin = store.config.page(type: "skincare") {
                        let done = LocalState.checkedCount(page: skin, at: now)
                        let count = skin.items?.count ?? 0
                        tile("护肤", value: count > 0 ? "\(done)/\(count)" : "—", icon: "sparkles", tint: .mint) { jump(skin.id) }
                    }
                    if let voice = store.config.page(type: "voice") {
                        tile("语音记录", value: "", icon: "waveform", tint: Color(red: 1, green: 0.74, blue: 0.57)) { jump(voice.id) }
                    }
                }
                HStack(spacing: 5) {
                    tool("顺序", "arrow.up.arrow.down", order)
                    tool("更新", store.isChecking ? "hourglass" : (store.hasPendingUpdate ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath")) {
                        if store.hasPendingUpdate { settings() }
                        else { Task { await store.checkForUpdate(manual: true) } }
                    }
                    .disabled(store.isChecking)
                    tool("设置", "gearshape.fill", settings)
                }
                if !store.statusText.isEmpty {
                    Text(store.statusText)
                        .font(layout.font(10)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 12)
                }
            }
            .padding(.top, 12).padding(.bottom, 12)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func todoCard(_ page: PageConfig) -> some View {
        let items = LocalState.visibleItems(page: page)
        let remaining = LocalState.remainingCount(page: page)
        let first = items.first { !LocalState.isChecked(pageId: page.id, itemId: $0.id) }
        return Button { jump(page.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Label("待办", systemImage: "checklist")
                    Spacer(minLength: 2)
                    Text("剩余 \(remaining) 项").monospacedDigit()
                }
                .foregroundStyle(Color(red: 0.82, green: 0.86, blue: 1))
                .font(layout.font(11, .medium))
                Text(first?.title ?? (items.isEmpty ? "暂无待办" : "全部完成"))
                    .font(layout.titleFont(16, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 61)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: layout.radius(18)))
        }
        .buttonStyle(PressableStyle())
    }

    private func tile(_ title: String, value: String, icon: String, tint: Color, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(layout.font(19, .semibold)).foregroundStyle(tint)
                Text(value.isEmpty ? title : title + " " + value).font(layout.font(12, .semibold)).lineLimit(1).minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 62)
            .background(tint.opacity(0.10))
            .background(Color.black.opacity(0.54))
            .clipShape(RoundedRectangle(cornerRadius: layout.radius(18)))
        }
        .buttonStyle(PressableStyle())
    }

    private func tool(_ title: String, _ icon: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(layout.font(16, .semibold))
                Text(title).font(layout.font(11, .medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// 所有卡片和浮起的卡片都在同一坐标系内。拖动时跟踪 ID，不靠可见行号。
struct PageOrderView: View {
    @EnvironmentObject private var store: ConfigStore
    @Environment(\.watchLayout) private var layout
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var items: [PageConfig] = []
    @State private var scroll: Double = 0
    @State private var active: String?
    @State private var finger: CGFloat = 0
    @State private var liftedAt: CGFloat?
    @State private var moved = false
    @State private var grab: CGFloat = 0
    @State private var startScroll: Double?
    @State private var press: Task<Void, Never>?
    @State private var isScrolling = false
    @FocusState private var focused: Bool
    @GestureState private var touching = false
    private var crown: Binding<Double> {
        Binding(get: { scroll }, set: { next in
            if startScroll == nil && active == nil { scroll = next }
        })
    }
    private var row: CGFloat { max(35, 32 * CGFloat(layout.resolvedFontScale)) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 3) {
                Text(active == nil ? "首页固定 · 长按拖动排序" : "松手放下，再点完成")
                    .font(layout.font(11)).foregroundStyle(.secondary)
                GeometryReader { bounds in
                    let height = bounds.size.height
                    let limit = Double(max(0, row * CGFloat(items.count) - height))
                    ZStack(alignment: .top) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, page in
                            let lifted = active == page.id
                            card(page, lifted)
                                .offset(y: lifted ? finger - grab : CGFloat(i) * row - CGFloat(scroll))
                                .zIndex(lifted ? 1 : 0)
                                .accessibilityAdjustableAction { direction in
                                    move(page.id, to: i + (direction == .increment ? 1 : -1))
                                }
                        }
                    }
                    .frame(width: bounds.size.width, height: height, alignment: .top)
                    .contentShape(Rectangle()).clipped()
                    .gesture(sortGesture(limit: limit))
                    .focusable(true).focused($focused)
                    .digitalCrownRotation(crown, from: 0, through: max(1, limit), by: 10,
                                          sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: false)
                    .task(id: active) {
                        while active != nil && !Task.isCancelled {
                            let delta: Double = finger < 24 ? -3 : (finger > height - 24 ? 3 : 0)
                            if moved && delta != 0 {
                                scroll = min(limit, max(0, scroll + delta))
                                follow()
                            }
                            do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        store.savePageOrder(items.map(\.id))
                        WKInterfaceDevice.current().play(.success)
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            items = store.orderedPages.filter { $0.type != "glance" && $0.id != "rail-ticket" }
            focused = true
        }
        .onChange(of: touching) { _, down in if !down { finish() } }
        .onDisappear { finish() }
    }

    private func card(_ page: PageConfig, _ lifted: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: page.symbolName).frame(width: 18).foregroundStyle(.mint)
            Text(page.title).font(layout.font(13, .medium)).lineLimit(1).minimumScaleFactor(0.78)
            Spacer(minLength: 0)
            Image(systemName: "line.3.horizontal").font(layout.font(12)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .frame(height: row - 3)
        .background(lifted ? Color.indigo : Color(white: 0.14), in: RoundedRectangle(cornerRadius: layout.radius(13)))
        .padding(.horizontal, lifted ? 0 : 3)
    }

    private func sortGesture(limit: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, down, _ in down = true }
            .onChanged { value in
                finger = value.location.y
                if startScroll == nil {
                    startScroll = scroll
                    let y = value.startLocation.y + CGFloat(scroll)
                    let i = Int(floor(y / row))
                    guard items.indices.contains(i) else { return }
                    grab = y - CGFloat(i) * row
                    let id = items[i].id
                    press = Task { @MainActor in
                        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                        guard !Task.isCancelled, startScroll != nil, !isScrolling else { return }
                        liftedAt = finger
                        active = id
                        WKInterfaceDevice.current().play(.click)
                    }
                }
                if active != nil {
                    if let liftedAt, abs(finger - liftedAt) >= 5 { moved = true }
                    if moved { follow() }
                }
                else if isScrolling || abs(value.translation.height) > 6 {
                    press?.cancel()
                    isScrolling = true
                    scroll = min(limit, max(0, (startScroll ?? scroll) - Double(value.translation.height)))
                }
            }
            .onEnded { _ in finish() }
    }

    private func follow() {
        guard let active else { return }
        let y = finger - grab + CGFloat(scroll)
        move(active, to: Int((y / row).rounded()))
    }

    private func move(_ id: String, to candidate: Int) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let target = min(items.count - 1, max(0, candidate))
        guard i != target else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.13)) {
            let page = items.remove(at: i)
            items.insert(page, at: target)
        }
    }

    private func finish() {
        press?.cancel()
        press = nil
        if active != nil { WKInterfaceDevice.current().play(.click) }
        withAnimation(reduceMotion ? nil : .spring(response: 0.23, dampingFraction: 0.93)) { active = nil }
        liftedAt = nil
        moved = false
        startScroll = nil
        isScrolling = false
    }
}
