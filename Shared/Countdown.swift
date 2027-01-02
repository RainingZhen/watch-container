import Foundation

/// 倒计时只依赖目标和当前时刻。上次唤醒的时刻永远不充当计时起点。
struct RailCountdown {
    enum Phase: Equatable {
        case unavailable
        case days(Int)
        case minutes(Int)
        case seconds(Int)
        case onSale
    }

    let phase: Phase
    let nextUpdate: Date?

    // 铁路按北京时间开售，设备所在时区和系统日历不参与日期计算。
    private static let beijing: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar
    }()

    init(target: Date?, now: Date = .now, secondsVisible: Bool = true) {
        guard let target else {
            phase = .unavailable
            nextUpdate = nil
            return
        }
        let left = target.timeIntervalSince(now)
        if left <= 0 {
            phase = .onSale
            nextUpdate = nil
        } else if left >= 86_400 {
            let calendar = Self.beijing
            let today = calendar.startOfDay(for: now)
            let saleDay = calendar.startOfDay(for: target)
            let days = calendar.dateComponents([.day], from: today, to: saleDay).day ?? 1
            phase = .days(max(1, days))
            // 每到零点减一天。恰好剩 24 小时仍显示 1 天，下一秒切换为时分。
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
            nextUpdate = min(tomorrow, target.addingTimeInterval(-86_399))
        } else if left <= 300 && secondsVisible {
            let seconds = Int(ceil(left))
            phase = .seconds(seconds)
            nextUpdate = target.addingTimeInterval(-Double(seconds - 1))
        } else {
            // 整分钟显示。醒屏时最迟在还剩 5 分钟这一刻切换为秒。
            let minutes = Int(left / 60)
            phase = .minutes(minutes)
            let tick = target.addingTimeInterval(1 - Double(minutes) * 60)
            nextUpdate = min(tick, secondsVisible ? target.addingTimeInterval(-300) : target)
        }
    }

    /// 小组件沿用首页的天数切换时刻，最后一天交给系统计时文本，开售时再更新。
    static func widgetDates(target: Date, after start: Date) -> [Date] {
        var dates: [Date] = []
        var cursor = start
        while cursor < target, dates.count < 8 {
            let clock = RailCountdown(target: target, now: cursor)
            if case .days = clock.phase, let next = clock.nextUpdate {
                cursor = next
            } else {
                cursor = target
            }
            dates.append(cursor)
        }
        return dates
    }

    var text: String {
        switch phase {
        case .unavailable: return "未设置时间"
        case .onSale: return "已开售"
        case .days(let n): return "\(n) 天"
        case .minutes(let n):
            if n == 0 { return "不足 1 分" }
            return n >= 60 ? "\(n / 60) 小时 \(n % 60) 分" : "\(n) 分"
        case .seconds(let n): return String(format: "%02d:%02d", n / 60, n % 60)
        }
    }

    /// 用户确认前给出确定的时间。若确认时该时间已过，需要重新选择。
    static func reminderDate(target: Date, now: Date = .now) -> Date? {
        guard target > now else { return nil }
        let early = target.addingTimeInterval(-300)
        return early > now ? early : target
    }
}
