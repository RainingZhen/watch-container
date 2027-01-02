import Foundation

@main
struct PagingTests {
    static func main() {
        // 做饭第 7 步反转到第 6 步、连转后反向、转过首尾均不能滞留或回绕。
        let recipe = [0, 1, 2, 4, 3, 6, 5, 6, 5, 4, 1, 0]
        precondition(recipe.compactMap { WatchPaging.detent(Double($0), in: 0...6) } == recipe)
        for invalid in [Double.nan, .infinity, -1, 0.5, 7] {
            precondition(WatchPaging.detent(invalid, in: 0...6) == nil)
        }
        let browser = [0, -1, 0, 1, 0, -1, 0, 8, 7]
        precondition(browser.compactMap { WatchPaging.detent(Double($0), in: -1...8) } == browser)
        precondition(WatchPaging.detent(-2, in: -1...8) == nil)
        precondition(WatchPaging.detent(9, in: -1...8) == nil)
        precondition(WatchPaging.advance(0, by: -1, count: 9) == 0)
        precondition(WatchPaging.advance(8, by: 1, count: 9) == 8)
        precondition(!WatchPaging.commits(7, projected: 200, width: 198))
        precondition(!WatchPaging.commits(130, projected: -20, width: 198))
        precondition(WatchPaging.commits(30, projected: 110, width: 198))
        precondition(WatchPaging.lock(.undecided, x: 8, y: 12, threshold: 6) == .vertical)
        precondition(WatchPaging.lock(.vertical, x: 80, y: 18, threshold: 6) == .vertical)
        precondition(WatchPaging.lock(.horizontal, x: 0, y: 0, threshold: 6) == .horizontal)
        precondition(WatchPaging.isTap(axis: .undecided, dx: 1, dy: 1, duration: 0.12))
        precondition(!WatchPaging.isTap(axis: .horizontal, dx: 0, dy: 0, duration: 0.2))
        precondition(!WatchPaging.isTap(axis: .undecided, dx: 0, dy: 0, duration: 0.5))
        for index in 0..<9 {
            let compact = WatchPaging.compactDots(index: index, position: CGFloat(index), count: 9)
            precondition(compact.map(\.x) == [0, 13, 26])
            precondition(compact.map(\.highlight) == [0, 1, 0])
            for delta in stride(from: CGFloat(-1), through: 1, by: 0.125) {
                let dots = WatchPaging.compactDots(index: index, position: CGFloat(index) + delta, count: 9)
                precondition(dots.map(\.x) == [0, 13, 26])
                precondition(dots.map(\.highlight).reduce(0, +) == 1)
                if index == 0 { precondition(dots[0].highlight == 0) }
                if index == 8 { precondition(dots[2].highlight == 0) }
            }
            for x in [CGFloat(50), 99, 148] {
                func result(_ delta: CGFloat) -> Int {
                    Int(WatchPaging.scrub(index: index, delta: delta, startX: x, width: 198, count: 9).rounded())
                }
                precondition(result(8 - x) == 0)
                precondition(result(190 - x) == 8)
                precondition(result(0) == index)
                if index < 8 { precondition(result(6) > index) }
                if index > 0 { precondition(result(-6) < index) }
            }
        }
        precondition(WatchPaging.compactDots(index: 1, position: 0.5, count: 9).map(\.highlight) == [0.5, 0.5, 0])
        precondition(WatchPaging.compactDots(index: 0, position: 0.5, count: 9).map(\.highlight) == [0, 0.5, 0.5])
        precondition(WatchPaging.compactDots(index: 0, position: 0, count: 1).count == 1)
        print("Page, crown and scrub checks passed")
    }
}
