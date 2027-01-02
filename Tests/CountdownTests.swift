import Foundation

@main
struct CountdownTests {
    static func main() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func clock(_ seconds: Double, lit: Bool = true) -> RailCountdown {
            RailCountdown(target: start.addingTimeInterval(seconds), now: start, secondsVisible: lit)
        }
        precondition(RailCountdown(target: nil).phase == .unavailable)
        precondition(RailCountdown(target: nil).nextUpdate == nil)
        checkBeijingDates()
        precondition(clock(86_401).nextUpdate == start.addingTimeInterval(2))
        precondition(clock(86_400).phase == .days(1))
        precondition(clock(86_400).nextUpdate == start.addingTimeInterval(1))
        precondition(clock(86_399).text == "23 小时 59 分")
        precondition(clock(19_920).text == "5 小时 32 分")
        precondition(clock(301).nextUpdate == start.addingTimeInterval(1))
        precondition(clock(300).text == "05:00")
        precondition(clock(299).text == "04:59")
        precondition(clock(298.5).nextUpdate == start.addingTimeInterval(0.5))
        precondition(clock(280, lit: false).phase == .minutes(4))
        precondition(clock(280, lit: false).nextUpdate == start.addingTimeInterval(41))
        precondition(clock(50, lit: false).nextUpdate == start.addingTimeInterval(50))
        precondition(clock(0.1).text == "00:01")
        precondition(clock(0).text == "已开售")
        precondition(clock(-1).nextUpdate == nil)

        let target = start.addingTimeInterval(15 * 86_400)
        precondition(RailCountdown.reminderDate(target: target, now: start) == target.addingTimeInterval(-300))
        precondition(RailCountdown.reminderDate(target: target, now: target.addingTimeInterval(-300)) == target)
        precondition(RailCountdown.reminderDate(target: target, now: target) == nil)
        // 连续停留 15 天，始终前进，已到售时不再调度。
        for lit in [true, false] {
            var time = start
            var ticks = 0
            while let date = RailCountdown(target: target, now: time, secondsVisible: lit).nextUpdate {
                precondition(date > time && date <= target)
                ticks += 1
                precondition(ticks < (lit ? 1_800 : 1_500))
                time = date
            }
            precondition(time == target)
        }
        print("Rail countdown and reminder checks passed")
    }

    private static func checkBeijingDates() {
        let iso = ISO8601DateFormatter()
        func date(_ stamp: String) -> Date { iso.date(from: stamp)! }
        let sale = date("2027-01-16T12:00:00+08:00")
        let morning = date("2027-01-02T09:31:00+08:00")
        let midnight = date("2027-01-03T00:00:00+08:00")
        for now in [morning, date("2027-01-02T12:00:00+08:00"), midnight.addingTimeInterval(-1)] {
            let clock = RailCountdown(target: sale, now: now)
            precondition(clock.text == "14 天" && clock.nextUpdate == midnight)
        }
        precondition(RailCountdown(target: sale, now: date("2027-01-02T16:00:00Z")).text == "13 天")
        let firstBatch = RailCountdown.widgetDates(target: sale, after: morning)
        precondition(firstBatch.count == 8 && firstBatch.first == midnight)
        precondition(firstBatch.last == date("2027-01-10T00:00:00+08:00"))

        let lastDay = date("2027-01-15T00:00:00+08:00")
        let noon = date("2027-01-15T12:00:00+08:00")
        let firstMinute = noon.addingTimeInterval(1)
        let before = lastDay.addingTimeInterval(-1)
        precondition(RailCountdown(target: sale, now: before).phase == .days(2))
        precondition(RailCountdown(target: sale, now: lastDay).nextUpdate == firstMinute)
        precondition(RailCountdown(target: sale, now: noon).phase == .days(1))
        precondition(RailCountdown(target: sale, now: firstMinute).text == "23 小时 59 分")
        precondition(RailCountdown.widgetDates(target: sale, after: before) == [lastDay, firstMinute, sale])
        precondition(RailCountdown.widgetDates(target: sale, after: firstMinute) == [sale])
        precondition(RailCountdown.widgetDates(target: sale, after: sale).isEmpty)

        // 零点开售时，倒数第一天的零点恰好剩 24 小时，下一秒才进入时分模式。
        let midnightSale = date("2027-01-16T00:00:00+08:00")
        precondition(RailCountdown.widgetDates(target: midnightSale, after: before)
                     == [lastDay, lastDay.addingTimeInterval(1), midnightSale])
    }
}
