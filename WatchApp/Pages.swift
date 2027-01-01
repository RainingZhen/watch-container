import SwiftUI
import WatchKit

/// 按 page.type 分发渲染。未知 type 占位不崩。
struct PageView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject var store: ConfigStore
    let page: PageConfig
    @Binding var selection: Int
    @Binding var cookStepIndex: Int

    var body: some View {
        switch page.type {
        case "glance":
            GlanceView(selection: $selection)
        case "countdown":
            CountdownView(page: page)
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
            CookingView(page: page, stepIndex: $cookStepIndex)
        case "todo":
            TodoView(page: page)
        default:
            VStack(spacing: 8) {
                Image(systemName: "questionmark.circle")
                Text("\(page.title) 需要升级壳子才能显示")
                    .font(layout.font(13)).foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    func jump(toType type: String) {
        if let index = store.orderedPages.firstIndex(where: { $0.type == type }) {
            selection = index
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
private struct FittedPage<Content: View>: View {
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

// MARK: - 负一屏

struct GlanceView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject var store: ConfigStore
    @Binding var selection: Int
    @State private var showOrder = false
    @State private var showSettings = false

    private var countdownPage: PageConfig? { store.config.page(type: "countdown") }
    private var todoPage: PageConfig? { store.config.page(type: "todo") }
    private var skincarePage: PageConfig? { store.config.page(type: "skincare") }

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
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.6) {
                HStack(spacing: layout.spacingValue) {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(verbatim: chineseDate(context.date))
                            .font(layout.titleFont(16))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    if let pending = store.pendingConfig {
                        Button {
                            store.applyPendingUpdate()
                            WKInterfaceDevice.current().play(.success)
                        } label: {
                            Text("更新 v\(pending.version)")
                                .font(layout.font(12, .bold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .padding(.vertical, 4).padding(.horizontal, 6)
                                .background(Color.green.opacity(0.3), in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .watchHeading()
                // 抢票倒计时主卡（16 天是抢票，不是回家）
                Button { jump(toType: "countdown") } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(countdownPage?.title ?? "抢票倒计时", systemImage: "tram.fill")
                                .font(layout.titleFont(15))
                                .lineLimit(1).minimumScaleFactor(0.8)
                            Text(countdownPage?.subtitle ?? "")
                                .font(layout.font(11)).opacity(0.85)
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .layoutPriority(1)
                        Spacer(minLength: 6)
                        Text("\(countdownPage?.daysRemaining ?? 0) 天")
                            .font(layout.titleFont(20, .bold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, layout.spacingValue * 0.6)
                    .background(
                        LinearGradient(colors: [Color(red: 0.23, green: 0.23, blue: 0.56),
                                                Color(red: 0.35, green: 0.34, blue: 0.84)],
                                       startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: layout.radius(24)))
                }
                .buttonStyle(PressableStyle())

                VStack(spacing: 0) {
                    glanceRow(icon: "checklist", title: "Muse 待办",
                              value: todoPage.map { "\(LocalState.remainingCount(page: $0)) 件" } ?? "") {
                        jump(toType: "todo")
                    }
                    glanceRow(icon: "sparkles", title: "护肤打卡",
                              value: skincarePage.map {
                                  "\(LocalState.checkedCount(page: $0))/\(($0.items ?? []).count)"
                              } ?? "") {
                        jump(toType: "skincare")
                    }
                    glanceRow(icon: "bolt.fill", title: "Codex 重置", value: "盯守中") {
                        jump(toType: "codex")
                    }
                }
                HStack(spacing: layout.spacingValue) {
                    smallButton(icon: "arrow.up.arrow.down", title: "顺序") {
                        showOrder = true
                    }
                    smallButton(icon: "arrow.triangle.2.circlepath",
                                title: store.isChecking ? "检查中" : "更新") {
                        Task { await store.checkForUpdate(manual: true) }
                    }
                    smallButton(icon: "gearshape", title: "设置") {
                        showSettings = true
                    }
                }
                if !store.statusText.isEmpty {
                    Text(store.statusText)
                        .font(layout.font(11)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .sheet(isPresented: $showOrder) { PageOrderView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    private func jump(toType type: String) {
        if let index = store.orderedPages.firstIndex(where: { $0.type == type }) {
            selection = index
        }
    }

    private func glanceRow(icon: String, title: String, value: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: icon)
                    .font(layout.font(13))
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                Text(value).font(layout.font(13, .bold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.vertical, layout.spacingValue * 0.5)
            .frame(minHeight: 24)
            .padding(.horizontal, 6)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            }
        }
        .buttonStyle(PressableStyle())
    }

    private func smallButton(icon: String, title: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(layout.font(11))
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 28)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: layout.radius(14)))
                .overlay(RoundedRectangle(cornerRadius: layout.radius(14))
                    .stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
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

struct CountdownView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    @State private var reminded = LocalState.flag("railReminderSet")
    private let dusk = Color(red: 0.045, green: 0.04, blue: 0.14)
    private let warm = Color(red: 1, green: 0.88, blue: 0.70)

    var body: some View {
        FittedPage(inset: 13, alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.3) {
                // 倒计时与提醒共用点击区，避开画面中部的车头。
                if reminded {
                    countdown
                    Label("已设置提醒 · 1月15日 15:00", systemImage: "checkmark")
                        .font(layout.font(11, .semibold))
                        .foregroundStyle(warm)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(minHeight: 20)
                } else {
                    Button {
                        withAnimation(.easeOut(duration: 0.26)) { reminded = true }
                        LocalState.setFlag(true, key: "railReminderSet")
                        WKInterfaceDevice.current().play(.success)
                    } label: {
                        VStack(alignment: .leading, spacing: layout.spacingValue * 0.3) {
                            countdown
                            HStack(spacing: 3) {
                                Image(systemName: "bell.fill").foregroundStyle(warm)
                                Text("提醒我")
                            }
                            .font(layout.font(10.5, .semibold))
                            .padding(.horizontal, 7)
                            .frame(minHeight: 20)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(warm.opacity(0.52), lineWidth: 0.6))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                }
                if let subtitle = page.subtitle {
                    Text(subtitle)
                        .font(layout.font(12, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, layout.spacingValue * 0.3)
                }
                if let detail = page.body {
                    Text(detail)
                        .font(layout.font(10.5, .medium)).opacity(0.9)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.55), radius: 1.5, y: 1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { painting }
    }

    private var countdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.title)
                .font(layout.titleFont(10.5)).foregroundStyle(warm)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(String(page.daysRemaining ?? 0))
                    .font(layout.titleFont(25, .heavy)).monospacedDigit()
                Text("天").font(layout.titleFont(13, .bold))
            }
        }
    }

    // 保留原画的天空、车身与灯光。暗色只从左下和底边渐入。
    private var painting: some View {
        GeometryReader { bounds in
            ZStack {
                if let image = page.image {
                    Image(image)
                        .resizable().scaledToFill()
                        .frame(width: bounds.size.width, height: bounds.size.height)
                }
                LinearGradient(stops: [
                    .init(color: dusk.opacity(0.25), location: 0),
                    .init(color: .clear, location: 0.21),
                    .init(color: .clear, location: 0.62),
                    .init(color: dusk.opacity(0.80), location: 0.78),
                    .init(color: dusk.opacity(0.94), location: 1)
                ], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [dusk.opacity(0.92), dusk.opacity(0.62), .clear],
                               center: UnitPoint(x: 0, y: 0.62), startRadius: 0,
                               endRadius: bounds.size.width * 0.48)
            }
            .clipped()
        }
        .ignoresSafeArea()
    }
}

struct SkincareView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    @State private var checked: [String: Bool] = [:]

    private var items: [ChecklistItem] { page.items ?? [] }
    private var doneCount: Int { items.filter { checked[$0.id] == true }.count }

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
                Text(doneCount == items.count && !items.isEmpty
                     ? "今日护肤全完成" : "还剩 \(items.count - doneCount) 项 · 点一项完成一项")
                    .font(layout.font(11)).opacity(0.95)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .shadow(color: .black.opacity(0.7), radius: 3)
            }
        }
        .background { ArtBackground(imageName: page.image, dim: 0.48) }
        .onAppear {
            for item in items {
                checked[item.id] = LocalState.isChecked(pageId: page.id, itemId: item.id)
            }
        }
    }

    private func checkButton(_ item: ChecklistItem) -> some View {
        let isDone = checked[item.id] ?? false
        return Button {
            let newValue = !isDone
            checked[item.id] = newValue
            LocalState.setChecked(newValue, pageId: page.id, itemId: item.id)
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

// MARK: - 信息行页（Codex / 天气）

struct InfoRowsView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.65) {
                Label(page.title, systemImage: page.symbolName).font(layout.titleFont())
                    .watchHeading()
                if let subtitle = page.subtitle {
                    Text(subtitle).font(layout.font(13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(page.rows ?? []) { row in
                    HStack(alignment: .firstTextBaseline, spacing: layout.spacingValue) {
                        Text(row.label).font(layout.font(13))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        Text(row.value).font(layout.font(13, .bold))
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, layout.spacingValue * 0.4)
                    .padding(.horizontal, 6)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                    }
                }
                if let body = page.body {
                    Text(body).font(layout.font(11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - 快捷按钮

struct ActionsView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject var store: ConfigStore
    let page: PageConfig
    @State private var status: String?

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.65) {
                Label(page.title, systemImage: page.symbolName).font(layout.titleFont())
                    .watchHeading()
                if let subtitle = page.subtitle {
                    Text(subtitle).font(layout.font(13)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                let column = GridItem(.flexible(), spacing: layout.spacingValue)
                LazyVGrid(columns: [column, column], spacing: layout.spacingValue) {
                    ForEach(page.actions ?? []) { action in
                        Button {
                            status = "已发送：\(action.title)，处理中…"
                            WKInterfaceDevice.current().play(.click)
                            Task {
                                let sent = await ChannelService.shared.send(
                                    action: action.id, payload: action.title, store: store)
                                status = sent
                                    ? "\(action.title)：已发出，办完震动告诉你"
                                    : "\(action.title)：已排队（等 token/网络）"
                            }
                        } label: {
                            VStack(spacing: layout.spacingValue * 0.35) {
                                Image(systemName: action.symbolName)
                                    .font(layout.titleFont())
                                Text(action.title).font(layout.font(13, .bold))
                                    .lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, layout.spacingValue * 0.55)
                            .frame(minHeight: 44)
                            .background(Color.white.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: layout.radius(22)))
                            .overlay(RoundedRectangle(cornerRadius: layout.radius(22))
                                .stroke(Color.white.opacity(0.13), lineWidth: 1))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                Text(status ?? page.body ?? "结果 Bark 推回手表")
                    .font(layout.font(11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - 取快递

struct ParcelView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject var store: ConfigStore
    let page: PageConfig
    @State private var done = LocalState.flag("parcelDone")

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.65) {
                Label(page.title, systemImage: page.symbolName).font(layout.titleFont())
                    .watchHeading()
                Text(page.location ?? page.subtitle ?? "")
                    .font(layout.font(13)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(page.code ?? "暂无取件码")
                    .font(layout.font(31, .heavy)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.55)
                if let detail = page.detail {
                    Text(detail).font(layout.font(13))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if done {
                    Label("已取件 · 已同步", systemImage: "checkmark")
                        .font(layout.font(12))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, layout.spacingValue)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .transition(.opacity)
                } else {
                    Button {
                        withAnimation(.easeOut(duration: 0.26)) { done = true }
                        LocalState.setFlag(true, key: "parcelDone")
                        WKInterfaceDevice.current().play(.success)
                        Task { await ChannelService.shared.send(
                            action: "parcel-done",
                            payload: page.code ?? "", store: store) }
                    } label: {
                        Text("取完了")
                            .font(layout.titleFont())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, layout.spacingValue)
                            .background(Color.white.opacity(0.94), in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(PressableStyle())
                    .transition(.opacity)
                }
                if let body = page.body {
                    Text(body).font(layout.font(11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - 说给 Muse（听写输入）

struct VoiceView: View {
    @Environment(\.watchLayout) private var layout
    @EnvironmentObject var store: ConfigStore
    let page: PageConfig
    @State private var draft = ""
    @State private var status = "点输入框说话，发送后我后台处理"

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.65) {
                Label(page.title, systemImage: page.symbolName).font(layout.titleFont())
                    .watchHeading()
                if let subtitle = page.subtitle {
                    Text(subtitle).font(layout.font(13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // watchOS 点输入框弹出系统听写/键盘
                TextField("点这里说话…", text: $draft)
                Button {
                    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    draft = ""
                    status = "已发送，后台处理中，办完震动告诉你"
                    WKInterfaceDevice.current().play(.success)
                    Task {
                        let sent = await ChannelService.shared.send(
                            action: "voice", payload: text, store: store)
                        if !sent { status = "已排队（等 token/网络），不会丢" }
                    }
                } label: {
                    Label("发送给 Muse", systemImage: "paperplane.fill")
                        .font(layout.titleFont())
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, layout.spacingValue)
                        .background(Color(red: 0.35, green: 0.34, blue: 0.84),
                                    in: Capsule())
                }
                .buttonStyle(PressableStyle())
                Text(status).font(layout.font(11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - 做饭 SOP（一页一步，表冠下一步）

struct CookingView: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    @Binding var stepIndex: Int

    private var steps: [CookStep] { page.steps ?? [] }
    private var index: Int {
        steps.isEmpty ? 0 : min(max(0, stepIndex), steps.count - 1)
    }

    var body: some View {
        FittedPage {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.55) {
                Label(page.title, systemImage: page.symbolName)
                    .font(layout.titleFont(16))
                    .watchHeading()
                if let subtitle = page.subtitle {
                    Text(subtitle).font(layout.font(11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if steps.indices.contains(index) {
                    HStack(spacing: layout.spacingValue) {
                        ProgressView(value: Double(index + 1),
                                     total: Double(max(steps.count, 1)))
                            .tint(Color(red: 0.35, green: 0.34, blue: 0.84))
                        Text("\(index + 1)/\(steps.count)")
                            .font(layout.font(13, .bold)).monospacedDigit()
                            .fixedSize()
                    }
                    Text(steps[index].title)
                        .font(layout.titleFont(20, .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let note = steps[index].note {
                        Text(note).font(layout.font(13)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: layout.spacingValue) {
                        Button {
                            stepIndex = max(0, index - 1)
                            WKInterfaceDevice.current().play(.click)
                        } label: {
                            Label("上一步", systemImage: "chevron.left")
                                .font(layout.font(13, .bold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, layout.spacingValue)
                                .background(Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(index == 0)
                        Button {
                            stepIndex = min(steps.count - 1, index + 1)
                            WKInterfaceDevice.current().play(.click)
                        } label: {
                            Label("下一步", systemImage: "chevron.right")
                                .font(layout.font(13, .bold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, layout.spacingValue)
                                .background(Color(red: 0.35, green: 0.34, blue: 0.84),
                                            in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(index >= steps.count - 1)
                    }
                }
                if let body = page.body {
                    Text(body).font(layout.font(11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
