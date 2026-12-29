import Foundation

/// The eight picks: a wide pass over every axis, then a narrow one around each answer.
struct Session {
    struct Round { let axis: Int, fine: Bool }
    let tuning: Tuning, level: Double
    private(set) var values: [Double]
    private(set) var queue = (0..<4).map { Round(axis: $0, fine: false) } + (0..<4).map { Round(axis: $0, fine: true) }
    private(set) var index = 0
    private(set) var flipped = Bool.random()
    private var past: [(values: [Double], queue: [Round], index: Int, flipped: Bool)] = []

    init(_ t: Tuning) { tuning = t; level = t.sessionLevel(); values = t.centers }

    var finished: Bool { index >= queue.count }
    var round: Round { queue[min(index, queue.count - 1)] }
    var canUndo: Bool { !past.isEmpty }

    /// side 0 = left, 1 = right. Which side has more is random, so position can't bias the choice.
    func option(_ side: Int) -> [Double] {
        let a = Axis.all[round.axis], step = round.fine ? a.fine : a.coarse
        var v = values; v[round.axis] += (side == 1) != flipped ? step : -step
        return v
    }
    /// Plays every option equally loud, because louder almost always seems better.
    func trim(_ g: [Double]) -> Double { level - tuning.loudness(g) }
    /// nil = no audible difference: keep the middle and skip the finer question about it.
    mutating func pick(_ side: Int?) {
        guard !finished else { return }
        past.append((values, queue, index, flipped))
        if let side { values = option(side) }
        else { let r = round; if !r.fine { queue.removeAll { $0.axis == r.axis && $0.fine } } }
        index += 1; flipped = Bool.random()
    }
    mutating func undo() {
        guard let p = past.popLast() else { return }
        (values, queue, index, flipped) = (p.values, p.queue, p.index, p.flipped)
    }
}
