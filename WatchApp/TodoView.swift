import SwiftUI
import WatchKit

/// Muse 待办：实色卡、进度环、点圆圈完成、右滑完成、左滑删除、撒花（简化粒子）。
struct TodoView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    @State private var doneMap: [String: Bool] = [:]
    @State private var deletedIds: Set<String> = []
    @State private var confettiKey = 0

    private var visibleItems: [ChecklistItem] {
        (page.items ?? []).filter { !deletedIds.contains($0.id) }
    }
    private var doneCount: Int {
        visibleItems.filter { doneMap[$0.id] ?? false }.count
    }
    private var progress: Double {
        visibleItems.isEmpty ? 0 : Double(doneCount) / Double(visibleItems.count)
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.35) {
                HStack(spacing: layout.spacingValue) {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.15), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(Color(red: 0.35, green: 0.34, blue: 0.84),
                                    style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 0.3), value: progress)
                        Text("\(Int(progress * 100))%")
                            .font(layout.font(10, .bold)).monospacedDigit()
                            .padding(.horizontal, 2)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(width: 26, height: 26)
                    Text(page.title)
                        .font(layout.titleFont(14))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Text("\(doneCount)/\(visibleItems.count)")
                        .font(layout.font(12, .bold)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityLabel("已完成 \(doneCount) 项，共 \(visibleItems.count) 项")
                }
                .padding(.horizontal, 6)
                .padding(.top, 2)

                List {
                    ForEach(visibleItems) { item in
                        todoRow(item)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 1, leading: 4,
                                                      bottom: 1, trailing: 4))
                            .swipeActions(edge: .leading) {
                                Button {
                                    setDone(item, !(doneMap[item.id] ?? false))
                                } label: {
                                    Label("完成", systemImage: "checkmark")
                                }
                                .tint(Color(red: 0.35, green: 0.34, blue: 0.84))
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    deletedIds.insert(item.id)
                                    LocalState.setDeleted(true, pageId: page.id, itemId: item.id)
                                    WKInterfaceDevice.current().play(.click)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 40)
                // 底部留白走 safeAreaInset：列表占满高度，
                // 最后一行滚到底时才避开胶囊，不压缩可视区。
                .safeAreaInset(edge: .bottom) {
                    Color.clear.frame(height: layout.capsuleClearanceValue)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if confettiKey > 0 {
                ConfettiView()
                    .id(confettiKey)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            for item in page.items ?? [] {
                doneMap[item.id] = LocalState.isChecked(pageId: page.id, itemId: item.id)
                if LocalState.isDeleted(pageId: page.id, itemId: item.id) {
                    deletedIds.insert(item.id)
                }
            }
        }
    }

    private func todoRow(_ item: ChecklistItem) -> some View {
        let isDone = doneMap[item.id] ?? false
        return Button {
            setDone(item, !isDone)
        } label: {
            HStack(spacing: layout.spacingValue) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(layout.titleFont())
                    .foregroundStyle(isDone
                        ? Color(red: 0.35, green: 0.9, blue: 0.55)
                        : Color.white.opacity(0.7))
                VStack(alignment: .leading, spacing: 1) {
                    // 标签与详情共用第二行，标题可用整行宽度。
                    Text(item.title)
                        .font(layout.font(13, .bold))
                        .strikethrough(isDone)
                        .lineLimit(2).minimumScaleFactor(0.85)
                    if item.detail != nil || item.tag != nil {
                        HStack(spacing: layout.spacingValue * 0.5) {
                            if let detail = item.detail {
                                Text(detail)
                                    .font(layout.font(11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                            Spacer(minLength: 0)
                            if let tag = item.tag {
                                Text(tag)
                                    .font(layout.font(10, .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                    .background(Color.white.opacity(0.12), in: Capsule())
                                    .layoutPriority(1)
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
            .opacity(isDone ? 0.55 : 1)
        }
        .buttonStyle(PressableStyle())
    }

    private func setDone(_ item: ChecklistItem, _ value: Bool) {
        doneMap[item.id] = value
        LocalState.setChecked(value, pageId: page.id, itemId: item.id)
        WKInterfaceDevice.current().play(value ? .success : .click)
        if value { confettiKey += 1 }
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
