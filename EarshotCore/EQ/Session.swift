import Foundation

/// The picks, one part of the sound at a time. The sound so far is always one of the two sides, against one with a bit more or less.
/// Leaving the target takes a second win with the sides swapped, and a third pick if those two disagree, so a lucky guess changes nothing.
struct Session {
    private struct State {
        var values: [Double], song: [Double]?, level = 0.0
        var axis = 0, index = 0
        var up = Bool.random()          // whether the other side has more or less
        var turned = false              // the first direction was turned down
        var moved = false               // this part has left the target
        var wins = 0, losses = 0        // for the change being tried
        var flipped = Bool.random()
        var fill = [0.0, 0, 0, 0]
    }
    let tuning: Tuning
    private let level: Double
    private var now: State, past: [State] = []

    init(_ t: Tuning, song: [Double]? = nil) {
        tuning = t; level = t.sessionLevel(); now = State(values: t.centers, song: song)
        settle()
    }

    var values: [Double] { now.values }
    var axis: Int { min(now.axis, 3) }
    var index: Int { now.index }
    var finished: Bool { now.axis > 3 }
    var canUndo: Bool { !past.isEmpty }
    /// How far along each part is, 0 to 1. Every answer moves it, also one that has to be asked again.
    var fill: [Double] { now.fill }

    private var other: [Double] { var v = now.values; v[axis] += (now.up ? 1 : -1) * tuning.axes[axis].step; return v }
    /// side 0 = left, 1 = right. Which side has the change is random, so position can't bias the choice.
    func option(_ side: Int) -> [Double] { (side == 1) != now.flipped ? other : now.values }
    /// Plays both options equally loud.
    func trim(_ side: Int) -> Double { now.level - tuning.loudness(option(side), song: now.song) }
    /// The level that keeps the finished sound exactly as loud as it was in the last pick.
    var finalLevel: Double { now.level - tuning.loudness(values, song: now.song) + tuning.loudness(values) }

    /// nil = either is fine, which keeps the sound so far. song: what is playing now, to level the next two sides with.
    mutating func pick(_ side: Int?, song: [Double]? = nil) {
        guard !finished else { return }
        past.append(now)
        let part = axis, won = side.map { ($0 == 1) != now.flipped } ?? false
        if won { now.wins += 1 } else { now.losses += 1 }
        var left = 2                                        // the fewest answers this part still needs
        if won, now.moved || now.wins == 2 {
            now.values = other; now.moved = true; now.wins = 0; now.losses = 0; now.flipped = Bool.random()
            left = abs(other[part] - tuning.centers[part]) > tuning.axes[part].reach + 1e-9 ? 0 : 1
        } else if !won, now.moved || now.wins == 0 || now.losses == 2 {
            left = now.moved || now.turned ? 0 : 1
            now.up.toggle(); now.turned = true; now.wins = 0; now.losses = 0; now.flipped = Bool.random()
        } else { now.flipped = now.losses == 0 ? !now.flipped : Bool.random() }     // the same question again: sides swapped, then either way
        now.fill[part] += (1 - now.fill[part]) / Double(left + 1)
        if left == 0 { now.axis += 1; now.up = Bool.random(); now.turned = false; now.moved = false }
        now.index += 1
        if !finished { now.song = song; settle() }
    }
    mutating func undo() { if let p = past.popLast() { now = p } }

    /// Holds for the whole pick, whatever the song does.
    private mutating func settle() {
        now.level = [now.values, other].reduce(level) { min($0, tuning.loudness($1, song: now.song) - tuning.peak($1)) }
    }
}
