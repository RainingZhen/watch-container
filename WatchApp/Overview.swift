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
                        Task { await store.checkForUpdate(manual: true) }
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
        .buttonStyle(PageTapStyle())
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
        .buttonStyle(PageTapStyle())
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
        .buttonStyle(PageTapStyle())
    }
}

/// 所有卡片和浮起的卡片都在同一坐标系内。拖动时跟踪 ID，不靠可见行号。
struct PageOrderView: View {
    @EnvironmentObject private var store: ConfigStore
    @Environment(\.watchLayout) private var layout
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var items: [PageConfig] = []
    @State private var scroll: CGFloat = 0
    @State private var active: String?
    @State private var finger: CGFloat?
    @State private var liftedAt: CGFloat?
    @State private var moved = false
    @State private var grab: CGFloat = 0
    @State private var press: Task<Void, Never>?
    @State private var glide: Task<Void, Never>?
    @State private var isScrolling = false
    @FocusState private var focused: Bool
    @GestureState private var touching = false
    private var row: CGFloat { max(35, 32 * CGFloat(layout.resolvedFontScale)) }

    // 表冠读写连续的行数，手指和浮起的卡片仍使用同一个视口内的点数。
    private func crown(limit: CGFloat) -> Binding<Double> {
        Binding(get: { Double(scroll / row) }, set: { next in
            guard finger == nil, next.isFinite else { return }
            stopGlide()
            scroll = min(limit, max(0, CGFloat(next) * row))
        })
    }

    var body: some View {
        NavigationStack {
            GeometryReader { bounds in
                let height = bounds.size.height
                let limit = max(0, row * CGFloat(items.count) - height)
                ZStack(alignment: .top) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, page in
                        let lifted = active == page.id
                        card(page, index: i, lifted: lifted)
                            .offset(y: lifted ? liftedTop : CGFloat(i) * row - scroll)
                            .zIndex(lifted ? 1 : 0)
                    }
                }
                .frame(width: bounds.size.width, height: height, alignment: .top)
                .contentShape(Rectangle()).clipped()
                .gesture(sortGesture(limit: limit))
                .focusable(true).focused($focused)
                .digitalCrownRotation(crown(limit: limit), from: 0, through: max(0.01, Double(limit / row)),
                                      sensitivity: .high, isContinuous: false, isHapticFeedbackEnabled: false)
                .onChange(of: limit) { _, maximum in
                    stopGlide()
                    scroll = min(scroll, maximum)
                }
                .task(id: moved ? limit : nil) {
                    // 越靠近边缘滚得越快，卡片保持在手指下方。
                    let edge = min(row, height * 0.2)
                    while moved, let finger, edge > 0, !Task.isCancelled {
                        let speed = min(1, max(0, (finger - height + edge) / edge))
                                  - min(1, max(0, (edge - finger) / edge))
                        let next = min(limit, max(0, scroll + speed * row * 0.075))
                        if next != scroll {
                            scroll = next
                            follow()
                        }
                        do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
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
            if items.isEmpty { items = store.orderedPages.filter { $0.type != "glance" } }
            focused = true
        }
        .onChange(of: touching) { _, down in if !down && finger != nil { finish() } }
        .onDisappear { stopGlide(); finish() }
    }

    @ViewBuilder
    private func card(_ page: PageConfig, index: Int, lifted: Bool) -> some View {
        let locked = page.id == "rail-ticket"
        let label = HStack(spacing: 7) {
            Image(systemName: page.symbolName).frame(width: 18).foregroundStyle(.mint)
            Text(page.title).font(layout.font(13, .medium)).lineLimit(1).minimumScaleFactor(0.78)
            Spacer(minLength: 0)
            Image(systemName: locked ? "lock.fill" : "line.3.horizontal")
                .font(layout.font(12)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .frame(height: row - 3)
        .background(lifted ? Color.indigo : Color(white: 0.14), in: RoundedRectangle(cornerRadius: layout.radius(13)))
        .padding(.horizontal, lifted ? 0 : 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(page.title))
        if locked {
            label.accessibilityValue("固定首页")
        } else {
            label.accessibilityAdjustableAction { direction in
                move(page.id, to: CGFloat(index + (direction == .increment ? 1 : -1)))
            }
        }
    }

    private func sortGesture(limit: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, down, _ in down = true }
            .onChanged { value in
                let previous = finger
                let y = value.location.y
                finger = y
                if previous == nil {
                    // 按停惯性的这一指只负责滚动，不会意外提起滑过的卡片。
                    isScrolling = glide != nil
                    stopGlide()
                    if !isScrolling { scheduleLift(at: value.startLocation.y) }
                }
                if active != nil {
                    if let liftedAt, abs(y - liftedAt) >= 5 { moved = true }
                    if moved { follow() }
                } else if isScrolling || abs(value.translation.height) >= 3 || abs(value.translation.width) >= 6 {
                    press?.cancel()
                    let lastY = isScrolling ? (previous ?? value.startLocation.y) : value.startLocation.y
                    isScrolling = true
                    scroll = min(limit, max(0, scroll + lastY - y))
                }
            }
            .onEnded { value in
                if isScrolling && abs(value.translation.height) >= 3 {
                    coast(value.translation.height - value.predictedEndTranslation.height, limit: limit)
                }
                finish()
            }
    }

    private func scheduleLift(at y: CGFloat) {
        let i = Int(floor((y + scroll) / row))
        guard items.indices.contains(i), items[i].id != "rail-ticket" else { return }
        let id = items[i].id
        press = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled, let finger, !isScrolling else { return }
            grab = finger + scroll - CGFloat(i) * row
            liftedAt = finger
            active = id
            WKInterfaceDevice.current().play(.click)
        }
    }

    private func stopGlide() {
        glide?.cancel()
        glide = nil
    }

    private func coast(_ remaining: CGFloat, limit: CGFloat) {
        guard !reduceMotion, remaining.isFinite else { return }
        let start = scroll
        let travel = min(2 * row, max(-2 * row, remaining * 0.4))
        let end = min(limit, max(0, start + travel))
        guard abs(end - start) > 1 else { return }
        // 逐帧更新真实偏移量，手指按停时可以直接从当前帧接手。
        glide = Task { @MainActor in
            for frame in 1...12 {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                guard !Task.isCancelled else { return }
                let left = 1 - CGFloat(frame) / 12
                scroll = end + (start - end) * left * left
            }
            glide = nil
        }
    }

    private var liftedTop: CGFloat {
        min(row * CGFloat(items.count - 1) - scroll, max(row - scroll, (finger ?? 0) - grab))
    }

    private func follow() {
        guard let active else { return }
        move(active, to: (liftedTop + scroll) / row)
    }

    private func move(_ id: String, to position: CGFloat) {
        // 首页不参与重排。跨过半行后再多走一点，避免交界处轻微抖动反复换位。
        guard id != "rail-ticket", let i = items.firstIndex(where: { $0.id == id }),
              abs(position - CGFloat(i)) > 0.58 else { return }
        let target = min(items.count - 1, max(1, Int(position.rounded())))
        guard target != i else { return }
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
        finger = nil
        isScrolling = false
    }
}
