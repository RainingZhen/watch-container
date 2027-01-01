import SwiftUI
import WatchKit
import UserNotifications

/// 兼容已有的「计时预设：高压锅 20 分 · 焯水 3 分 · 静置 10 分」配置。
private struct CookPreset {
    let label: String
    let minutes: Int

    static func parse(_ body: String?) -> [CookPreset] {
        guard let body, body.hasPrefix("计时预设：") else { return [] }
        return body.dropFirst("计时预设：".count).split(separator: "·").compactMap { item in
            var parts = item.split(whereSeparator: \.isWhitespace)
            guard parts.popLast() == "分", let number = parts.popLast(),
                  let minutes = Int(number), (1...1440).contains(minutes),
                  !parts.isEmpty else { return nil }
            return CookPreset(label: parts.joined(separator: " "), minutes: minutes)
        }
    }
}

/// 不注册任何表冠操作。进入独立详情后才切换为分步控制。
struct CookingPreview: View {
    @Environment(\.watchLayout) private var layout
    let page: PageConfig
    let open: () -> Void

    private var duration: String? {
        if page.detail != nil, let subtitle = page.subtitle, !subtitle.isEmpty { return subtitle }
        // 旧配置没有总时长。预设计时不包括准备食材等时间。
        let sum = CookPreset.parse(page.body).reduce(0) { $0 + $1.minutes }
        return sum > 0 ? "预设计时 \(sum) 分" : nil
    }

    var body: some View {
        Button(action: open) {
            VStack(spacing: layout.spacingValue * 0.6) {
                Label(page.title, systemImage: page.symbolName)
                    .font(layout.titleFont(15))
                    .watchHeading()
                StewCover().accessibilityHidden(true)
                Text(page.detail ?? page.title)
                    .font(layout.titleFont(20, .bold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: layout.spacingValue) {
                    Image(systemName: "play.fill").imageScale(.small)
                    Text("\(page.steps?.count ?? 0) 步")
                    if let duration { Text("· \(duration)") }
                }
                .font(layout.font(13, .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 14)
                .frame(minHeight: 30)
                .foregroundStyle(Color(red: 0.2, green: 0.065, blue: 0.02))
                .background(Color(red: 1, green: 0.74, blue: 0.46), in: Capsule())
            }
            .padding(.top, 12)
            .padding(.horizontal, 9)
            .padding(.bottom, layout.capsuleClearanceValue)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RadialGradient(colors: [Color(red: 0.55, green: 0.21, blue: 0.1),
                                                Color(red: 0.13, green: 0.055, blue: 0.09)],
                                       center: UnitPoint(x: 0.52, y: 0.4), startRadius: 4, endRadius: 145))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("点按从第一步开始")
    }
}

/// 按可用空间等比绘制炖锅，保留标题、菜名和预计时间的空间。
private struct StewCover: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 138, size.height / 98)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -69, y: -49)

            func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
            }
            context.fill(ellipse(12, 84, 114, 12), with: .color(.black.opacity(0.27)))
            for x: CGFloat in [5, 105] {
                context.stroke(ellipse(x, 49, 28, 13), with: .color(.orange), lineWidth: 5)
            }
            var pot = Path()
            pot.move(to: CGPoint(x: 17, y: 48))
            pot.addCurve(to: CGPoint(x: 121, y: 48), control1: CGPoint(x: 20, y: 106),
                         control2: CGPoint(x: 118, y: 106))
            pot.closeSubpath()
            context.fill(pot, with: .linearGradient(Gradient(colors: [.orange, .red, .brown]),
                                                     startPoint: CGPoint(x: 24, y: 44),
                                                     endPoint: CGPoint(x: 104, y: 90)))
            context.fill(ellipse(15, 29, 108, 36), with: .color(.white.opacity(0.95)))
            context.fill(ellipse(19, 33, 100, 29), with: .color(Color(red: 0.8, green: 0.22, blue: 0.06)))
            for (i, x) in [30, 43, 56, 67, 79, 90, 101].enumerated() {
                let y = i.isMultiple(of: 2) ? 41 : 34
                let chunk = Path(roundedRect: CGRect(x: CGFloat(x), y: CGFloat(y), width: 13, height: 10), cornerRadius: 3)
                context.fill(chunk, with: .color([Color.yellow, .brown, .orange][i % 3]))
            }
            for x: CGFloat in [52, 72, 87] {
                context.fill(ellipse(x, 51, 9, 4), with: .color(.green))
            }
            for x: CGFloat in [48, 67, 86] {
                let y: CGFloat = x == 67 ? 5 : 11
                var steam = Path()
                steam.move(to: CGPoint(x: x, y: 27))
                steam.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x + 10, y: 19),
                               control2: CGPoint(x: x - 9, y: 14))
                context.stroke(steam, with: .color(.white.opacity(0.65)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
    }
}

struct CookingView: View {
    @Environment(\.watchLayout) private var layout
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var crownFocused: Bool
    @State private var index = 0
    @State private var nextInput: TimeInterval = 0
    let page: PageConfig

    private var steps: [CookStep] { page.steps ?? [] }
    private var presets: [CookPreset] { CookPreset.parse(page.body) }

    private var detent: Binding<Double> {
        Binding(get: { Double(index) }, set: { value in
            guard crownFocused, scenePhase == .active,
                  ProcessInfo.processInfo.systemUptime >= nextInput else { return }
            move(to: WatchPaging.step(from: index, to: value, count: steps.count))
        })
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.7) {
                if steps.indices.contains(index) {
                    let step = steps[index]
                    HStack(spacing: layout.spacingValue) {
                        ProgressView(value: Double(index + 1), total: Double(steps.count))
                            .tint(.orange)
                        Text("\(index + 1)/\(steps.count)")
                            .font(layout.font(13, .bold))
                            .monospacedDigit().fixedSize()
                    }
                    ViewThatFits(in: .vertical) {
                        instructions(step).fixedSize(horizontal: false, vertical: true)
                        ScrollView { instructions(step) }.focusable(false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    stepButtons
                } else {
                    Text("暂无步骤").font(layout.font(14)).foregroundStyle(.secondary)
                }
                if !presets.isEmpty {
                    CookingTimer(pageID: page.id, presets: presets)
                }
            }
            .padding(.horizontal, 6)
            .focusable(steps.count > 1)
            .focused($crownFocused)
            .digitalCrownRotation(detent: detent, from: 0, through: Double(max(1, steps.count - 1)),
                                  by: 1, sensitivity: .low, isContinuous: false,
                                  isHapticFeedbackEnabled: false)
            .onAppear { acquireCrown() }
            .onChange(of: steps.count) { _, count in
                index = min(index, max(0, count - 1))
                acquireCrown()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { acquireCrown() }
            }
            .navigationTitle(page.detail ?? page.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("返回", systemImage: "chevron.left") }
                }
            }
        }
    }

    private func instructions(_ step: CookStep) -> some View {
        VStack(alignment: .leading, spacing: layout.spacingValue * 0.5) {
            Text(step.title).font(layout.titleFont(18, .bold))
            if let note = step.note {
                Text(note).font(layout.font(13)).foregroundStyle(.secondary)
            }
            if presets.isEmpty, let body = page.body {
                Text(body).font(layout.font(11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stepButtons: some View {
        HStack(spacing: layout.spacingValue) {
            Button { move(to: index - 1) } label: {
                Label("上一步", systemImage: "chevron.left")
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(.white.opacity(0.12), in: Capsule())
            }
            .disabled(index == 0)
            Button { move(to: index + 1) } label: {
                HStack(spacing: 3) {
                    Text("下一步")
                    Image(systemName: "chevron.right")
                }
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(Color.orange.opacity(0.25), in: Capsule())
            }
            .disabled(index == steps.count - 1)
        }
        .buttonStyle(PressableStyle())
        .font(layout.font(13, .semibold))
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func acquireCrown() {
        // 忽略打开详情或从通知权限弹窗回来时尚未结束的转动。
        nextInput = ProcessInfo.processInfo.systemUptime + 0.25
        crownFocused = steps.count > 1
    }

    private func move(to target: Int) {
        guard steps.indices.contains(target), target != index else { return }
        nextInput = ProcessInfo.processInfo.systemUptime + 0.12
        index = target
        WKInterfaceDevice.current().play(.click)
    }
}

/// 一个菜谱同时只运行一个计时。结束时间独立存储，返回预览或落腕不重置。
private struct CookingTimer: View {
    private struct Countdown: Codable {
        var id = "cook." + UUID().uuidString
        let label: String
        let start: Date
        let end: Date
        var scheduled = false
    }

    @Environment(\.watchLayout) private var layout
    @AppStorage private var data: Data
    let presets: [CookPreset]

    init(pageID: String, presets: [CookPreset]) {
        self.presets = presets
        _data = AppStorage(wrappedValue: Data(), "cooking.timer.\(pageID)")
    }

    private var running: Countdown? {
        try? JSONDecoder().decode(Countdown.self, from: data)
    }

    var body: some View {
        if let timer = running {
            TimelineView(.explicit([timer.start, timer.end])) { context in
                let finished = context.date >= timer.end
                Button { stop(timer) } label: {
                    HStack(spacing: layout.spacingValue) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(timer.label).font(layout.font(12, .medium))
                            if !timer.scheduled && !finished {
                                Text("仅屏幕计时").font(layout.font(10)).foregroundStyle(.orange)
                            }
                        }
                        Spacer(minLength: 0)
                        if finished {
                            Text("计时结束").font(layout.font(13, .semibold))
                        } else {
                            Text(timerInterval: timer.start...timer.end, countsDown: true)
                                .monospacedDigit().font(layout.font(16, .bold)).foregroundStyle(.orange)
                        }
                        Image(systemName: finished ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(layout.font(19)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 7)
                    .frame(minHeight: 36)
                    .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: layout.radius(14)))
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint(finished ? "点按收起" : "点按取消计时")
            }
        } else {
            HStack(spacing: layout.spacingValue * 0.6) {
                ForEach(presets.indices, id: \.self) { index in
                    let preset = presets[index]
                    Button { start(preset) } label: {
                        VStack(spacing: 0) {
                            Text(preset.label).font(layout.font(11))
                            Text("\(preset.minutes) 分")
                                .font(layout.font(13, .semibold)).foregroundStyle(.orange)
                        }
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: layout.radius(14)))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint("点按开始计时")
                }
            }
        }
    }

    private func stop(_ timer: Countdown) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [timer.id])
        data = Data()
        WKInterfaceDevice.current().play(.click)
    }

    private func start(_ preset: CookPreset) {
        guard running == nil else { return }
        let start = Date.now
        var timer = Countdown(label: preset.label, start: start,
                              end: start.addingTimeInterval(Double(preset.minutes) * 60))
        guard let initial = try? JSONEncoder().encode(timer) else { return }
        data = initial
        WKInterfaceDevice.current().play(.click)
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
                let settings = await center.notificationSettings()
                guard settings.authorizationStatus == .authorized, settings.alertSetting != .disabled,
                      running?.id == timer.id, timer.end > .now else { return }
                let content = UNMutableNotificationContent()
                content.title = "\(timer.label)计时结束"
                content.body = "\(preset.minutes) 分钟到了"
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(
                    timeInterval: max(1, timer.end.timeIntervalSinceNow), repeats: false)
                try await center.add(UNNotificationRequest(identifier: timer.id,
                                                           content: content, trigger: trigger))
                // 期间可能已经收起计时，绝不清理其他菜谱或抢票的通知。
                guard running?.id == timer.id else {
                    center.removePendingNotificationRequests(withIdentifiers: [timer.id])
                    return
                }
                timer.scheduled = true
                data = try JSONEncoder().encode(timer)
            } catch {
                // 计时继续，但界面保留「仅屏幕计时」，不承诺到点通知。
            }
        }
    }
}
