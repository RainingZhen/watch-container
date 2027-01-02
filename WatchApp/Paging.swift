import Foundation

/// 翻页和侧拉共用同一个手势，首先锁定方向，然后只交给一个目标。
enum WatchPaging {
    enum Axis { case undecided, horizontal, vertical }

    static func lock(_ current: Axis, x: CGFloat, y: CGFloat, threshold: CGFloat) -> Axis {
        guard current == .undecided, max(abs(x), abs(y)) >= threshold else { return current }
        return abs(x) > abs(y) * 1.25 ? .horizontal : .vertical
    }

    static func isTap(axis: Axis, dx: CGFloat, dy: CGFloat, duration: TimeInterval) -> Bool {
        axis == .undecided && abs(dx) < 6 && abs(dy) < 6 && duration < 0.3
    }

    static func advance(_ current: Int, by delta: Int, count: Int) -> Int {
        min(max(0, count - 1), max(0, current + delta))
    }

    // detent 已由系统按一格 1 取整。直接跟随刻度，连续转动时不能把多个刻度压成一步，
    // 否则显示位置会落后，反向一格时仍可能向前走。普通浏览允许 -1 表示总览。
    static func detent(_ value: Double, in bounds: ClosedRange<Int>) -> Int? {
        guard let target = Int(exactly: value), bounds.contains(target) else { return nil }
        return target
    }

    static func commits(_ movement: CGFloat, projected: CGFloat, width: CGFloat) -> Bool {
        guard abs(movement) >= 8, movement * projected >= 0 else { return false }
        return abs(movement) > width * 0.38 || abs(projected) > width * 0.50
    }

    // 从按下时所在位置分别向两边映射；较短的一侧也能直接拖到端点。
    static func scrub(index: Int, delta: CGFloat, startX: CGFloat, width: CGFloat, count: Int) -> CGFloat {
        guard count > 1, delta != 0 else { return CGFloat(index) }
        let distance = max(1, (delta < 0 ? startX : width - startX) - 8)
        let steps = CGFloat(delta < 0 ? index : count - 1 - index)
        let travel = max(0, abs(delta) - 3)
        let points = min(17, distance / max(1, steps))
        let progress = min(steps, max(abs(delta) >= 6 ? 0.51 : 0, travel / max(0.1, points - 3 / max(1, steps))))
        return CGFloat(index) + (delta < 0 ? -progress : progress)
    }

    // 收起时三个点始终等距。手指滑动只改变亮度和大小，停稳后中间点亮起。
    struct Dot {
        let x: CGFloat
        let highlight: CGFloat
    }

    static func compactDots(index: Int, position: CGFloat, count: Int) -> [Dot] {
        guard count > 0 else { return [] }
        guard count > 1 else { return [Dot(x: 0, highlight: 1)] }
        let page = min(CGFloat(count - 1), max(0, position))
        let delta = min(1, max(-1, page - CGFloat(index)))
        return [Dot(x: 0, highlight: max(0, -delta)),
                Dot(x: 13, highlight: 1 - abs(delta)),
                Dot(x: 26, highlight: max(0, delta))]
    }
}
