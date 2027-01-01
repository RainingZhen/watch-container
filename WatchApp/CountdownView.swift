import SwiftUI
import WatchKit

struct CountdownView: View {
    @Environment(\.watchLayout) private var layout
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var dimmed
    let page: PageConfig
    var isVisible = true

    @State private var now = Date.now
    @State private var pending: RailReminders.Pending?
    @State private var busy = false
    @State private var prompt: Prompt?
    private let dusk = Color(red: 0.045, green: 0.04, blue: 0.14)
    private let warm = Color(red: 1, green: 0.88, blue: 0.70)

    private enum Prompt: Identifiable {
        case schedule(Date), cancel(Date), error(String)
        var id: String { String(describing: self) }
    }

    private struct ClockKey: Equatable {
        let target: Date?
        let visible: Bool
        let active: Bool
    }

    private var clockKey: ClockKey {
        ClockKey(target: page.parsedTargetDate,
                 visible: isVisible && scenePhase != .background,
                 active: scenePhase == .active && !dimmed)
    }

    var body: some View {
        let key = clockKey
        let clock = RailCountdown(target: key.target, now: now, secondsVisible: key.active)
        FittedPage(inset: 13, alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: layout.spacingValue * 0.3) {
                if let target = key.target, target > now {
                    Button {
                        if let pending, pending.date > .now {
                            prompt = .cancel(pending.date)
                        } else if let date = RailCountdown.reminderDate(target: target) {
                            prompt = .schedule(date)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: layout.spacingValue * 0.3) {
                            countdown(clock)
                            reminderLabel
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(busy)
                } else {
                    countdown(clock)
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
        #if targetEnvironment(simulator)
        .onChange(of: clock.text, initial: true) { _, value in
            guard WatchPreview.scene == "rail-seconds", isVisible else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("rail-display")
            try? Data(value.utf8).write(to: url, options: .atomic)
        }
        #endif
        .task(id: key) {
            guard key.visible else { return }
            while !Task.isCancelled {
                now = .now
                let tick = RailCountdown(target: key.target, now: now, secondsVisible: key.active)
                guard let next = tick.nextUpdate else { return }
                do {
                    try await Task.sleep(for: .seconds(max(0.02, next.timeIntervalSinceNow)))
                } catch { return }
            }
        }
        .task(id: key) {
            guard key.visible, key.active, !busy else { return }
            let existing = await RailReminders.pending(for: page)
            if !Task.isCancelled && !busy { pending = existing }
        }
        .onChange(of: key.target) { _, _ in
            prompt = nil
            pending = nil
        }
        .alert(item: $prompt) { choice in
            switch choice {
            case .schedule(let date):
                return Alert(title: Text("设置抢票提醒？"),
                             message: Text("\(stamp(date)) 提醒"),
                             primaryButton: .default(Text("设置")) { changeReminder(date) },
                             secondaryButton: .cancel(Text("返回")))
            case .cancel(let date):
                return Alert(title: Text("取消抢票提醒？"), message: Text(stamp(date)),
                             primaryButton: .destructive(Text("取消提醒")) { changeReminder(nil) },
                             secondaryButton: .cancel(Text("保留")))
            case .error(let message):
                return Alert(title: Text("提醒未确认"), message: Text(message),
                             dismissButton: .default(Text("知道了")))
            }
        }
    }

    private func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = Calendar.current.component(.second, from: date) == 0
            ? "M月d日 HH:mm" : "M月d日 HH:mm:ss"
        return formatter.string(from: date)
    }

    private func changeReminder(_ date: Date?) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                if let date {
                    pending = try await RailReminders.schedule(page, at: date)
                } else {
                    try await RailReminders.cancel(page)
                    pending = nil
                }
                WKInterfaceDevice.current().play(.success)
            } catch {
                pending = await RailReminders.pending(for: page)
                prompt = .error(error.localizedDescription)
            }
        }
    }

    private var reminderLabel: some View {
        HStack(spacing: 3) {
            if busy {
                Text("确认中…")
            } else if let pending, pending.date > now {
                Image(systemName: pending.alertsAllowed ? "bell.badge.fill" : "bell.slash")
                    .foregroundStyle(warm)
                Text(pending.alertsAllowed ? "\(stamp(pending.date)) 提醒" : "请开启通知")
            } else {
                Image(systemName: "bell.fill").foregroundStyle(warm)
                Text("提醒我")
            }
        }
        .font(layout.font(10.5, .semibold))
        .lineLimit(1).minimumScaleFactor(0.75)
        .padding(.horizontal, 7)
        .frame(minHeight: 20)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(warm.opacity(0.52), lineWidth: 0.6))
    }

    private func countdown(_ clock: RailCountdown) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(page.title).font(layout.titleFont(10.5)).foregroundStyle(warm)
            if case .days(let count) = clock.phase {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(String(count)).font(layout.titleFont(25, .heavy)).monospacedDigit()
                    Text("天").font(layout.titleFont(13, .bold))
                }
            } else {
                Text(clock.text).font(layout.titleFont(22, .heavy)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.63)
            }
        }
    }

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
