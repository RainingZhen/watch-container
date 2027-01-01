import Foundation

@main
struct PagingTests {
    static func main() {
        precondition(WatchPaging.step(from: 2, to: 8, count: 9) == 3)
        precondition(WatchPaging.step(from: 5, to: 1, count: 9) == 4)
        precondition(WatchPaging.step(from: 5, to: .nan, count: 9) == 5)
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
        var centers = Set<CGFloat>()
        for index in 0..<9 {
            let compact = WatchPaging.compactDots(position: CGFloat(index), count: 9)
            precondition(compact.count == 3)
            precondition(compact.filter { $0.highlight == 1 }.count == 1)
            centers.insert(compact.first { $0.highlight == 1 }!.x)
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
        precondition(centers.count == 9)
        precondition(WatchPaging.compactDots(position: 0.5, count: 9)[0].highlight == 0.5)
        precondition(WatchPaging.compactDots(position: 0, count: 1).count == 1)
        print("Page, crown and scrub checks passed")
    }
}
