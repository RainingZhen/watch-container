import SwiftUI
import WidgetKit

struct AssistantEntry: TimelineEntry {
    let date: Date
    let config: AppConfig
    var shared = true
}

struct AssistantProvider: TimelineProvider {
    enum Schedule { case regular, countdown, skincare, launcher }
    var schedule: Schedule = .regular

    func placeholder(in context: Context) -> AssistantEntry {
        AssistantEntry(date: .now, config: SampleData.config)
    }

    func getSnapshot(in context: Context, completion: @escaping (AssistantEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AssistantEntry>) -> Void) {
        let entry = currentEntry()
        var entries = [entry]
        var policy = TimelineReloadPolicy.never
        if !entry.shared {
            policy = .after(entry.date.addingTimeInterval(3_600))
        } else {
            switch schedule {
            case .countdown:
                if let target = entry.config.countdownPage?.parsedTargetDate {
                    // 只排天数变化、最后一天和开售三个节点。最后一天使用系统计时文本。
                    var cursor = entry.date
                    while cursor < target, entries.count < 9 {
                        let remaining = target.timeIntervalSince(cursor)
                        let days = ceil(remaining / 86_400)
                        if remaining < 86_400 { cursor = target }
                        else if days <= 2 { cursor = target.addingTimeInterval(-86_399) }
                        else { cursor = target.addingTimeInterval(-(days - 1) * 86_400) }
                        entries.append(AssistantEntry(date: cursor, config: entry.config))
                    }
                    if cursor < target { policy = .atEnd }
                }
            case .skincare:
                let calendar = Calendar.current
                let midnight = calendar.startOfDay(for: entry.date)
                if let next = calendar.date(byAdding: .day, value: 1, to: midnight) {
                    entries.append(AssistantEntry(date: next, config: entry.config))
                    policy = .atEnd
                }
            case .launcher, .regular:
                break  // App 写入配置或勾选状态时主动刷新。
            }
        }
        completion(Timeline(entries: entries, policy: policy))
    }

    private func currentEntry() -> AssistantEntry {
        if schedule == .launcher { return AssistantEntry(date: .now, config: SampleData.config) }
        let shared = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedStorage.appGroupId) != nil
        return AssistantEntry(date: .now, config: SharedStorage.currentConfig(), shared: shared)
    }
}

extension AppConfig {
    private func widgetPage(_ id: String?, type: String) -> PageConfig? {
        if let id, let selected = page(id: id), selected.type == type { return selected }
        return page(type: type)
    }

    var countdownPage: PageConfig? {
        widgetPage(widget?.countdownPageId ?? "rail-ticket", type: "countdown")
    }
    var todoPage: PageConfig? {
        widgetPage(widget?.todoPageId, type: "todo")
    }
    var skincarePage: PageConfig? {
        widgetPage(widget?.skincarePageId, type: "skincare")
    }
    var codexPage: PageConfig? {
        widgetPage(widget?.codexPageId, type: "codex")
    }
}

func deepLink(_ pageId: String?) -> URL? {
    guard let pageId else { return URL(string: "watchcontainer://home") }
    return URL(string: "watchcontainer://page")?.appendingPathComponent(pageId)
}

struct AssistantLauncher: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AssistantLauncher", provider: AssistantProvider(schedule: .launcher)) { _ in
            AssistantIcon()
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("打开 Assistant")
        .description("点一下回到高铁倒计时首页")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner])
    }
}

private struct AssistantIcon: View {
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        Group {
            if mode == .fullColor, Bundle.main.url(forResource: "icon-1024", withExtension: "png") != nil {
                Image("icon-1024").resizable().scaledToFit().clipShape(Circle())
            } else {
                Image("AssistantFace")
                    .renderingMode(.template)
                    .resizable().scaledToFit()
                    .widgetAccentable()
            }
        }
        .accessibilityLabel("打开 Assistant")
        .widgetURL(deepLink(nil))
    }
}

// MARK: - 抢票倒计时小组件（圆形天数 / 长条 / 角落 / 内联 / 智能叠放长条）

struct CountdownWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AssistantEntry

    private var page: PageConfig? { entry.config.countdownPage }

    private var value: Text {
        guard entry.shared else { return Text("未同步") }
        guard let target = page?.parsedTargetDate else { return Text("无时间") }
        let clock = RailCountdown(target: target, now: entry.date)
        switch clock.phase {
        case .minutes, .seconds:
            return Text(timerInterval: entry.date...target, countsDown: true)
        default:
            return Text(clock.text)
        }
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                VStack(spacing: 0) {
                    value.font(.headline.bold()).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.42)
                    Text("抢票").font(.caption2)
                }
            case .accessoryCorner:
                value
                    .font(.headline.bold())
                    .lineLimit(1).minimumScaleFactor(0.42)
                    .widgetLabel {
                        Label(page?.title ?? "抢票倒计时", systemImage: "tram.fill")
                    }
            case .accessoryInline:
                Text("抢票 \(value)")
            default: // accessoryRectangular：长条 + 智能叠放
                VStack(alignment: .leading, spacing: 2) {
                    Label(page?.title ?? "抢票倒计时", systemImage: "tram.fill")
                        .font(.headline).widgetAccentable()
                    value.font(.title3.bold()).monospacedDigit()
                    Text(entry.shared ? (page?.subtitle ?? "点按查看") : "点按打开 Assistant")
                        .font(.caption2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .widgetURL(deepLink(page?.id))
    }
}

#if os(watchOS)
private let countdownFamilies: [WidgetFamily] = [.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline]
private let codexFamilies: [WidgetFamily] = [.accessoryCorner, .accessoryCircular]
#else
private let countdownFamilies: [WidgetFamily] = [.accessoryCircular, .accessoryRectangular, .accessoryInline]
private let codexFamilies: [WidgetFamily] = [.accessoryCircular]
#endif

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CountdownWidget", provider: AssistantProvider(schedule: .countdown)) { entry in
            CountdownWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("抢票倒计时")
        .description("抢票天数与实时倒计时，点进倒计时页")
        .supportedFamilies(countdownFamilies)
    }
}

// MARK: - 待办小组件（圆形件数 / 长条下一件事）

struct TodoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AssistantEntry

    private var page: PageConfig? { entry.config.todoPage }
    var body: some View {
        Group {
            if !entry.shared {
                Text("未同步").font(.caption2)
            } else if let page {
                details(page)
            } else {
                Text("无数据").font(.caption2)
            }
        }
        .widgetURL(deepLink(page?.id))
    }

    @ViewBuilder private func details(_ page: PageConfig) -> some View {
        let items = LocalState.visibleItems(page: page)
        let pending = items.filter { !LocalState.isChecked(page: page, itemId: $0.id, at: entry.date) }
        let remaining = pending.count
        if items.isEmpty {
            Text("无待办").font(.caption2)
        } else {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(remaining), in: 0...Double(items.count)) {
                    Image(systemName: "checklist")
                } currentValueLabel: {
                    Text("\(remaining)")
                }
                .gaugeStyle(.accessoryCircular)
            case .accessoryInline:
                Text("待办 \(remaining) 件")
            default:
                VStack(alignment: .leading, spacing: 2) {
                    Label("下一件事", systemImage: "checklist")
                        .font(.headline).widgetAccentable()
                    Text(pending.first?.title ?? "全部完成")
                        .font(.body.bold()).lineLimit(1).privacySensitive()
                    Text("待办 \(remaining) 件").font(.caption2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodoWidget", provider: AssistantProvider()) { entry in
            TodoWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Muse 待办")
        .description("待办剩余件数与下一件事，点进待办页")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - 护肤环 / Codex 角落

struct SkincareWidgetView: View {
    let entry: AssistantEntry
    private var page: PageConfig? { entry.config.skincarePage }

    var body: some View {
        Group {
            if !entry.shared {
                Text("未同步").font(.caption2)
            } else if let page, let total = page.items?.count, total > 0 {
                let done = LocalState.checkedCount(page: page, at: entry.date)
                Gauge(value: Double(done), in: 0...Double(total)) {
                    Image(systemName: "sparkles")
                } currentValueLabel: {
                    Text("\(done)/\(total)")
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                Text("无数据").font(.caption2)
            }
        }
        .widgetURL(deepLink(page?.id))
    }
}

struct SkincareWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SkincareWidget", provider: AssistantProvider(schedule: .skincare)) { entry in
            SkincareWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("护肤打卡")
        .description("今日护肤进度环，点进护肤页")
        .supportedFamilies([.accessoryCircular])
    }
}

struct CodexWidgetView: View {
    let entry: AssistantEntry
    private var page: PageConfig? { entry.config.codexPage }

    var body: some View {
        Image(systemName: entry.shared && page != nil ? "bolt.fill" : "bolt.slash")
            .font(.title3)
            .widgetLabel {
                Text(entry.shared ? (page?.title ?? "无数据") : "未同步")
            }
            .widgetURL(deepLink(page?.id))
    }
}

struct CodexWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CodexWidget", provider: AssistantProvider()) { entry in
            CodexWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Codex")
        .description("点按查看最近配置中的 Codex 信息")
        .supportedFamilies(codexFamilies)
    }
}

@main
struct WatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        CountdownWidget()
        TodoWidget()
        SkincareWidget()
        CodexWidget()
        AssistantLauncher()
    }
}
