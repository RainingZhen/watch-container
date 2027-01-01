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
        precondition(clock(14 * 86_400 + 12_000).text == "15 天")
        precondition(clock(86_401).nextUpdate == start.addingTimeInterval(1))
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
}
