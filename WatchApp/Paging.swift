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

    static func step(from index: Int, to value: Double, count: Int) -> Int {
        guard value.isFinite, value >= 0, value < Double(count) else { return index }
        return advance(index, by: (Int(value.rounded()) - index).signum(), count: count)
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
}
