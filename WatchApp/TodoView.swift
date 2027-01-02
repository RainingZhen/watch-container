import SwiftUI
import WatchKit

/// 浏览时整页只有「打开」一个操作。这里不用 List 或滚动视图，表冠由外层接收。
struct TodoPreview: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject private var store: ConfigStore
    let page: PageConfig
    let open: () -> Void

    var body: some View {
        let current = store.config.page(id: page.id) ?? page
        let items = LocalState.visibleItems(page: current)
        let done = LocalState.checkedCount(page: current)
        let progress = items.isEmpty ? 0 : CGFloat(done) / CGFloat(items.count)
        return Button(action: open) {
            VStack(spacing: min(7, layout.spacingValue * 0.7)) {
                HStack(spacing: layout.spacingValue * 0.65) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.15), lineWidth: 3)
                        Circle().trim(from: 0, to: progress)
                            .stroke(.mint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 0.25), value: progress)
                        Text("\(Int(progress * 100))%")
                            .font(layout.font(10, .bold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.65)
                    }
                    .frame(width: 25, height: 25)
                    Text(page.title == "Muse 待办" ? "待办" : page.title)
                        .font(layout.titleFont(14)).lineLimit(1).minimumScaleFactor(0.72)
                    Spacer(minLength: 0)
                    Text("\(done)/\(items.count)")
                        .font(layout.font(12, .bold)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                .watchHeading()
                .padding(.horizontal, 4)

                if items.isEmpty {
                    Text((current.items ?? []).isEmpty ? "暂无待办" : "待办已清空")
                        .font(layout.font(14))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(items.prefix(4)) { item in
                        previewRow(item)
                    }
                }
                HStack(spacing: 4) {
                    Text(items.isEmpty ? "查看列表" : "查看全部 \(items.count) 项")
                    Image(systemName: "chevron.right").imageScale(.small)
                }
                .font(layout.font(12, .semibold))
                .foregroundStyle(Color(red: 0.72, green: 0.74, blue: 1))
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PageTapStyle())
        .accessibilityHint("点按打开待办列表")
        .padding(.top, 12)
        .padding(.horizontal, 8)
        .padding(.bottom, layout.capsuleClearanceValue)
    }

    private func previewRow(_ item: ChecklistItem) -> some View {
        let done = LocalState.isChecked(pageId: page.id, itemId: item.id)
        return HStack(spacing: layout.spacingValue * 0.75) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(layout.font(14, .medium))
                .foregroundStyle(done ? Color.mint : Color.white.opacity(0.55))
            Text(item.title)
                .font(layout.font(13, .semibold))
                .strikethrough(done)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let tag = item.tag {
                Text(tag)
                    .font(layout.font(10, .medium))
                    .lineLimit(1)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.white.opacity(0.1), in: Capsule())
            }
        }
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, maxHeight: 36)
        .background(.white.opacity(0.085), in: RoundedRectangle(cornerRadius: layout.radius(14)))
        .opacity(done ? 0.65 : 1)
    }
}

/// 独立弹层中的列表。勾选、删除、恢复都使用与总览和小组件相同的数据。
struct TodoView: View {
    @Environment(\.watchLayout) private var layout
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var store: ConfigStore
    @FocusState private var listFocused: Bool
    let page: PageConfig
    @State private var confettiKey = 0

    var body: some View {
        let current = store.config.page(id: page.id) ?? page
        let items = LocalState.visibleItems(page: current)
        let deleted = (current.items ?? []).filter {
            LocalState.isDeleted(pageId: page.id, itemId: $0.id)
        }
        return NavigationStack {
            List {
                if items.isEmpty {
                    Text(deleted.isEmpty ? "暂无待办" : "已清空，可在下方恢复")
                        .font(layout.font(14)).foregroundStyle(.secondary)
                }
                ForEach(items) { item in
                    todoRow(item)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4))
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                setDeleted(item, true)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                }
                if !deleted.isEmpty {
                    Section("已删除 · 点按恢复") {
                        ForEach(deleted) { item in
                            Button { setDeleted(item, false) } label: {
                                Label(item.title, systemImage: "arrow.uturn.backward.circle")
                                    .font(layout.font(13))
                            }
                            .accessibilityHint("恢复这条待办")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .focused($listFocused)
            .onAppear { listFocused = true }
            .navigationTitle("待办 \(LocalState.checkedCount(page: current))/\(items.count)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("返回", systemImage: "chevron.left") }
                }
            }
            .overlay {
                if confettiKey > 0 && !reduceMotion {
                    ConfettiView().id(confettiKey)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }
    }

    private func todoRow(_ item: ChecklistItem) -> some View {
        let isDone = LocalState.isChecked(pageId: page.id, itemId: item.id)
        return Button {
            LocalState.setChecked(!isDone, pageId: page.id, itemId: item.id)
            store.objectWillChange.send()
            WKInterfaceDevice.current().play(isDone ? .click : .success)
            if !isDone { confettiKey += 1 }
        } label: {
            HStack(spacing: layout.spacingValue) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(layout.titleFont())
                    .foregroundStyle(isDone ? Color.mint : Color.white.opacity(0.7))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(layout.font(13, .bold))
                        .strikethrough(isDone)
                        .fixedSize(horizontal: false, vertical: true)
                    if item.detail != nil || item.tag != nil {
                        HStack(spacing: layout.spacingValue * 0.5) {
                            if let detail = item.detail {
                                Text(detail)
                                    .font(layout.font(11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            if let tag = item.tag {
                                Text(tag)
                                    .font(layout.font(10, .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                    .background(.white.opacity(0.12), in: Capsule())
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, layout.spacingValue * 0.5)
            .padding(.horizontal, 7)
            .frame(minHeight: 40)
            .background(Color(red: 0.11, green: 0.11, blue: 0.19),
                        in: RoundedRectangle(cornerRadius: layout.radius(18)))
            .opacity(isDone ? 0.6 : 1)
        }
        .buttonStyle(PressableStyle())
        .accessibilityValue(isDone ? "已完成，点按撤销完成" : "未完成，点按完成")
    }

    private func setDeleted(_ item: ChecklistItem, _ value: Bool) {
        LocalState.setDeleted(value, pageId: page.id, itemId: item.id)
        store.objectWillChange.send()
        WKInterfaceDevice.current().play(.click)
    }
}

/// 简化撒花：二十个小圆点从顶部飘落淡出。
struct ConfettiView: View {
    @State private var animate = false
    private let colors: [Color] = [.purple, .blue, .pink, .yellow, .green]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<20, id: \.self) { i in
                    Circle()
                        .fill(colors[i % colors.count])
                        .frame(width: 6, height: 6)
                        .position(
                            x: geo.size.width * CGFloat((i * 37) % 100) / 100,
                            y: animate ? geo.size.height * 0.9 : -10)
                        .opacity(animate ? 0 : 1)
                        .animation(.easeIn(duration: 0.9)
                            .delay(Double(i % 5) * 0.05), value: animate)
                }
            }
        }
        .onAppear { animate = true }
    }
}
