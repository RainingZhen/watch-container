import SwiftUI
import WidgetKit

/// 小组件数据：读 App 缓存配置 + 共享勾选状态。
/// App Group 被免费签名剥掉时读不到，降级样品数据，不崩。
struct AssistantEntry: TimelineEntry {
    let date: Date
    let config: AppConfig
}

struct AssistantProvider: TimelineProvider {
    func placeholder(in context: Context) -> AssistantEntry {
        AssistantEntry(date: .now, config: SampleData.config)
    }

    func getSnapshot(in context: Context, completion: @escaping (AssistantEntry) -> Void) {
        completion(AssistantEntry(date: .now, config: currentConfig()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AssistantEntry>) -> Void) {
        let entry = AssistantEntry(date: .now, config: currentConfig())
        // 每小时刷新；倒计时数字由 Text(timerInterval:) 自行走字，不耗预算。
        // App 应用新配置/勾选变化时也会 reloadAllTimelines。
        let next = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func currentConfig() -> AppConfig {
        SharedStorage.loadCachedConfig() ?? SampleData.config
    }
}

extension AppConfig {
    var countdownPage: PageConfig? {
        page(id: widget?.countdownPageId ?? "") ?? page(type: "countdown")
    }
    var todoPage: PageConfig? {
        page(id: widget?.todoPageId ?? "") ?? page(type: "todo")
    }
    var skincarePage: PageConfig? {
        page(id: widget?.skincarePageId ?? "") ?? page(type: "skincare")
    }
    var codexPage: PageConfig? {
        page(id: widget?.codexPageId ?? "") ?? page(type: "codex")
    }
}

func deepLink(_ pageId: String?) -> URL? {
    guard let pageId else { return nil }
    return URL(string: "watchcontainer://page/\(pageId)")
}

// MARK: - 抢票倒计时小组件（圆形天数 / 长条 / 角落 / 内联 / 智能叠放长条）

struct CountdownWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AssistantEntry

    private var page: PageConfig? { entry.config.countdownPage }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                VStack(spacing: 0) {
                    Text("\(page?.daysRemaining ?? 0)")
                        .font(.title3.bold()).monospacedDigit()
                    Text("天抢票").font(.caption2)
                }
            case .accessoryCorner:
                Text("\(page?.daysRemaining ?? 0)天")
                    .font(.headline.bold())
                    .widgetLabel {
                        Label(page?.title ?? "抢票倒计时", systemImage: "tram.fill")
                    }
            case .accessoryInline:
                Text("\(page?.title ?? "抢票倒计时") 还剩 \(page?.daysRemaining ?? 0) 天")
            default: // accessoryRectangular：长条 + 智能叠放
                VStack(alignment: .leading, spacing: 2) {
                    Label(page?.title ?? "抢票倒计时", systemImage: "tram.fill")
                        .font(.headline).widgetAccentable()
                    if let target = page?.parsedTargetDate, target > .now {
                        Text(timerInterval: Date.now...target, countsDown: true)
                            .font(.title3.bold()).monospacedDigit()
                    } else {
                        Text("开售了").font(.title3.bold())
                    }
                    Text(page?.subtitle ?? "").font(.caption2)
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
        StaticConfiguration(kind: "CountdownWidget", provider: AssistantProvider()) { entry in
            CountdownWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("抢票倒计时")
        .description("抢票天数与实时倒计时，点进倒计时页")
        .supportedFamilies(countdownFamilies)
    }
}

// MARK: - 待办小组件（圆形件数 / 长条下一件事+Codex）

struct TodoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AssistantEntry

    private var page: PageConfig? { entry.config.todoPage }
    private var remaining: Int {
        page.map { LocalState.remainingCount(page: $0) } ?? 0
    }
    private var nextItem: ChecklistItem? {
        guard let page else { return nil }
        return (page.items ?? []).first {
            !LocalState.isChecked(pageId: page.id, itemId: $0.id)
                && !LocalState.isDeleted(pageId: page.id, itemId: $0.id)
        }
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(remaining),
                      in: 0...Double(max((page?.items ?? []).count, 1))) {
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
                    Text(nextItem?.title ?? "全部完成")
                        .font(.body.bold()).lineLimit(1)
                    Text("待办 \(remaining) 件 · Codex 盯守中")
                        .font(.caption2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .widgetURL(deepLink(page?.id))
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
        let total = max((page?.items ?? []).count, 1)
        let done = page.map { LocalState.checkedCount(page: $0) } ?? 0
        Gauge(value: Double(done), in: 0...Double(total)) {
            Image(systemName: "sparkles")
        } currentValueLabel: {
            Text("\(done)/\(total)")
        }
        .gaugeStyle(.accessoryCircular)
        .widgetURL(deepLink(page?.id))
    }
}

struct SkincareWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SkincareWidget", provider: AssistantProvider()) { entry in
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
        Image(systemName: "bolt.fill")
            .font(.title3)
            .widgetLabel {
                Label("Codex 盯守中", systemImage: "bolt.fill")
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
        .configurationDisplayName("Codex 状态")
        .description("额度重置盯守状态，点进 Codex 页")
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
    }
}
