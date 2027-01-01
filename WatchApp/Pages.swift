import SwiftUI
import WatchKit

/// 按 page.type 分发渲染。未知 type 占位不崩。
struct PageView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject var store: ConfigStore
    let page: PageConfig
    let isVisible: Bool
    let open: () -> Void

    var body: some View {
        switch page.type {
        case "countdown":
            CountdownView(page: page, isVisible: isVisible)
        case "skincare":
            SkincareView(page: page)
        case "codex", "weather":
            InfoRowsView(page: page)
        case "actions":
            ActionsView(page: page)
        case "parcel":
            ParcelView(page: page)
        case "voice":
            VoiceView(page: page)
        case "cooking":
            CookingPreview(page: page, open: open)
        case "todo":
            TodoPreview(page: page, open: open)
        default:
            VStack(spacing: 8) {
                Image(systemName: "questionmark.circle")
                Text("\(page.title) 需要升级壳子才能显示")
                    .font(layout.font(13)).foregroundStyle(.secondary)
            }
            .padding()
        }
    }

}

extension View {
    /// 标题与右上角的系统时间同行，左上角避开表盘圆角。
    func watchHeading() -> some View {
        self.lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .padding(.leading, 12)
            .padding(.trailing, 52)
    }
}

/// 让常规内容直接排在一屏内，不让滚动容器与翻页表冠抢焦点。
/// 仅在较小屏幕、放大字号或在线内容过长时保留触摸滚动。
struct FittedPage<Content: View>: View {
    @Environment(\.watchLayout) private var layout
    let inset: CGFloat
    let alignment: Alignment
    let content: Content

    init(inset: CGFloat = 8, alignment: Alignment = .topLeading,
         @ViewBuilder content: () -> Content) {
        self.inset = inset
        self.alignment = alignment
        self.content = content()
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView {
                content.frame(maxWidth: .infinity, alignment: .leading)
            }
            .focusable(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .padding(.top, 12)
        .padding(.horizontal, inset)
        .padding(.bottom, layout.capsuleClearanceValue)
    }
}

// MARK: - 彩绘页（抢票倒计时 / 护肤）

struct ArtBackground: View {
    let imageName: String?
    /// 全幅暗化强度：亮彩绘（护肤）调高，保证白字可读。
    var dim: Double = 0.2
    var body: some View {
        ZStack {
            if let imageName {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
            }
            Color.black.opacity(dim)
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.82)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

struct SkincareView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    @EnvironmentObject var store: ConfigStore
    @Environment(\.scenePhase) private var phase
    @State private var day = Date.now

    private var items: [ChecklistItem] { page.items ?? [] }
    private var doneCount: Int { LocalState.checkedCount(page: page, at: day) }

    var body: some View {
        FittedPage(inset: 8) {
            VStack(alignment: .leading, spacing: layout.spacingValue) {
                HStack(spacing: layout.spacingValue) {
                    Label(page.title, systemImage: page.symbolName)
                        .font(layout.titleFont())
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Text("\(doneCount)/\(items.count)")
                        .font(layout.titleFont(17, .bold)).monospacedDigit()
                        .fixedSize()
                }
                .shadow(color: .black.opacity(0.6), radius: 3)
                .watchHeading()

                // 45 mm 的四个日常项目排成两行，卡片整块可点击。
                let column = GridItem(.flexible(), spacing: layout.spacingValue)
                LazyVGrid(columns: [column, column], spacing: layout.spacingValue) {
                    ForEach(items) { item in
                        checkButton(item)
                    }
                }
                Text(items.isEmpty ? "暂无护肤项目" : doneCount == items.count
                     ? "今日护肤全完成" : "还剩 \(items.count - doneCount) 项 · 点一项完成一项")
                    .font(layout.font(11)).opacity(0.95)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .shadow(color: .black.opacity(0.7), radius: 3)
            }
        }
        .background { ArtBackground(imageName: page.image, dim: 0.48) }
        .task(id: phase) {
            while phase == .active && !Task.isCancelled {
                day = .now
                let midnight = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: day)?.end
                do { try await Task.sleep(for: .seconds(max(1, midnight?.timeIntervalSinceNow ?? 3600))) }
                catch { return }
            }
        }
    }

    private func checkButton(_ item: ChecklistItem) -> some View {
        let isDone = LocalState.isChecked(page: page, itemId: item.id, at: day)
        return Button {
            let newValue = !LocalState.isChecked(page: page, itemId: item.id)
            LocalState.setChecked(newValue, page: page, itemId: item.id)
            day = .now
            store.objectWillChange.send()
            WKInterfaceDevice.current().play(newValue ? .success : .click)
        } label: {
            VStack(spacing: layout.spacingValue * 0.4) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(layout.titleFont(18, .regular))
                    .foregroundStyle(isDone ? Color.mint : Color.white)
                Text(item.title)
                    .font(layout.font(13, .semibold))
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, layout.spacingValue * 0.6)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.black.opacity(0.62),
                        in: RoundedRectangle(cornerRadius: layout.radius(15)))
            .overlay(RoundedRectangle(cornerRadius: layout.radius(15))
                .stroke(Color.white.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityValue(isDone ? "已完成" : "未完成")
    }
}

struct InfoRowsView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue) {
                Label(page.title, systemImage: page.symbolName)
                    .font(layout.titleFont()).watchHeading()
                Text("配置快照 · 非实时").font(layout.font(11, .semibold))
                    .foregroundStyle(.orange).lineLimit(1)
                if let subtitle = page.subtitle {
                    Text(subtitle).font(layout.titleFont(15)).lineLimit(2).minimumScaleFactor(0.76)
                }
                if let rows = page.rows, !rows.isEmpty {
                    ForEach(rows) { row in
                        HStack(spacing: 5) {
                            Text(row.label).font(layout.font(12)).foregroundStyle(.secondary)
                            Spacer(minLength: 1)
                            Text(row.value).font(layout.font(13, .semibold)).lineLimit(2).minimumScaleFactor(0.76)
                        }
                        .padding(.horizontal, 8).frame(minHeight: 27)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: layout.radius(11)))
                    }
                } else { Text("暂无记录").font(layout.font(13)) }
            }
        }
    }
}

struct ActionsView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    @State private var action: ActionItem?
    @State private var status = "点选后确认内容，存到发件箱"

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue) {
                Label(page.title, systemImage: page.symbolName).font(layout.titleFont()).watchHeading()
                let column = GridItem(.flexible(), spacing: layout.spacingValue)
                LazyVGrid(columns: [column, column], spacing: layout.spacingValue) {
                    ForEach(page.actions ?? []) { item in
                        Button { action = item } label: {
                            VStack(spacing: 4) {
                                Image(systemName: item.symbolName).foregroundStyle(.mint).font(layout.font(17))
                                Text(item.title).font(layout.font(13, .medium)).lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity, minHeight: 53)
                            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: layout.radius(17)))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                Text(status).font(layout.font(11)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .sheet(item: $action) { item in
            ActionForm(item: item) { status = "已存到手表发件箱，尚未发送" }
        }
    }
}

private struct ActionForm: View {
    @Environment(\.dismiss) private var dismiss
    let item: ActionItem
    let saved: () -> Void
    @State private var note = ""
    @State private var when = Date().addingTimeInterval(3600)
    @State private var failed = false

    private var text: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var reminder: Bool { item.id == "remind-me" }
    private var expense: Bool { item.id == "record-expense" }

    var body: some View {
        NavigationStack {
            Form {
                TextField(expense ? "金额和用途" : (reminder ? "提醒内容" : "补充说明（选填）"), text: $note)
                if reminder {
                    DatePicker("期望时间", selection: $when, in: Date()...)
                    Text("这是给 Muse 的请求。保存后还需手动发送，不会设置系统闹钟。").font(.footnote)
                }
                Button("存入发件箱") {
                    let time = reminder ? ISO8601DateFormatter().string(from: when) : ""
                    let payload = [item.title, time, text].filter { !$0.isEmpty }.joined(separator: " · ")
                    guard LocalState.enqueue(action: item.id, payload: payload) else { failed = true; return }
                    saved()
                    WKInterfaceDevice.current().play(.click)
                    dismiss()
                }
                .disabled(((expense || reminder) && text.isEmpty) || (reminder && when <= .now))
                if failed { Text("未保存，请重试") }
            }.navigationTitle(item.title)
        }
    }
}

struct ParcelView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    @State private var editing = false
    @State private var local: PageConfig?
    @State private var done = false
    private var key: String { "localParcel." + page.id }
    private var item: PageConfig { local ?? page }

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue) {
                Label(page.title, systemImage: page.symbolName).font(layout.titleFont()).watchHeading()
                if item.parcelCode.isEmpty {
                    Image(systemName: "shippingbox").font(layout.font(26)).foregroundStyle(.mint)
                    Text("暂无待取包裹").font(layout.titleFont(15))
                    Text("取件信息只保存在手表上").font(layout.font(11)).foregroundStyle(.secondary)
                } else {
                    Text(item.location ?? "取件码").font(layout.font(13)).lineLimit(2)
                    Text(item.parcelCode).font(layout.titleFont(28, .bold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.55).privacySensitive()
                    if let detail = item.detail { Text(detail).font(layout.font(11)).lineLimit(2) }
                    Button {
                        done.toggle()
                        LocalState.setParcelDone(done, page: item)
                        WKInterfaceDevice.current().play(.click)
                    } label: {
                        Label(done ? "已取件 · 撤销" : "标记已取件", systemImage: done ? "arrow.uturn.backward" : "checkmark")
                            .font(layout.font(13, .semibold))
                    }
                    .tint(done ? .gray : .green)
                }
                Button(item.parcelCode.isEmpty ? "添加取件码" : "录入新包裹") { editing = true }
                    .font(layout.font(13, .semibold))
            }
        }
        .onChange(of: [page.id, page.parcelCode, page.location ?? ""], initial: true) { _, _ in
            let data = UserDefaults.standard.data(forKey: key)
            local = data.flatMap { try? JSONDecoder().decode(PageConfig.self, from: $0) }
            done = LocalState.parcelDone(page: local ?? page)
        }
        .sheet(isPresented: $editing) {
            ParcelEntry(canClear: local != nil) { code, location in
                if code.isEmpty {
                    UserDefaults.standard.removeObject(forKey: key)
                    local = nil
                    done = LocalState.parcelDone(page: page)
                } else {
                    var next = PageConfig(id: page.id, type: page.type, title: page.title)
                    next.code = code
                    next.location = location.isEmpty ? nil : location
                    guard let data = try? JSONEncoder().encode(next) else { return }
                    UserDefaults.standard.set(data, forKey: key)
                    local = next
                    done = false
                    LocalState.setParcelDone(false, page: next)
                }
            }
        }
    }
}

private struct ParcelEntry: View {
    @Environment(\.dismiss) private var dismiss
    let canClear: Bool
    let save: (String, String) -> Void
    @State private var code = ""
    @State private var location = ""
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("取件码", text: $code)
                TextField("位置（选填）", text: $location)
                Button(canClear ? "替换本地包裹" : "保存到手表") {
                    save(code.trimmingCharacters(in: .whitespacesAndNewlines), location)
                    dismiss()
                }.disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if canClear {
                    Button("移除本地包裹", role: .destructive) { confirmClear = true }
                        .alert("移除后将显示原配置中的包裹", isPresented: $confirmClear) {
                            Button("移除", role: .destructive) { save("", ""); dismiss() }
                            Button("取消", role: .cancel) {}
                        }
                }
            }.navigationTitle("取件信息")
        }
    }
}

struct VoiceView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    @AppStorage("voiceDraft") private var draft = ""
    @State private var status = "只存手表，逐条确认后发送"
    @State private var showOutbox = false

    private var empty: Bool { draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: min(layout.spacingValue * 0.8, 7)) {
                Label(page.title, systemImage: page.symbolName).font(layout.titleFont()).watchHeading()
                TextField("说点什么…", text: $draft).privacySensitive()
                Button {
                    guard LocalState.enqueue(action: "voice", payload: draft) else { status = "未保存，草稿已保留"; return }
                    draft = ""
                    status = "已存到手表，尚未发送"
                    WKInterfaceDevice.current().play(.click)
                } label: {
                    Label("存入发件箱", systemImage: "tray.and.arrow.down.fill")
                        .font(layout.font(14, .semibold))
                        .foregroundStyle(empty ? Color.white.opacity(0.5) : Color.white)
                        .frame(maxWidth: .infinity, minHeight: 35)
                        .background(empty ? Color.white.opacity(0.10) : Color.indigo, in: Capsule())
                }
                .buttonStyle(PressableStyle()).disabled(empty)
                Button { showOutbox = true } label: {
                    Label("查看发件箱", systemImage: "tray.full.fill")
                        .font(layout.font(13, .semibold)).foregroundStyle(.mint)
                        .frame(maxWidth: .infinity, minHeight: 35)
                        .background(Color.mint.opacity(0.14), in: Capsule())
                }
                .buttonStyle(PressableStyle())
                Text(status).font(layout.font(11)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.74).frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $showOutbox) { NavigationStack { OutboxView() } }
    }
}
