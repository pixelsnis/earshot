import Foundation

/// One adjustable part of the sound. Everything the listener can influence is one of these four.
struct Axis {
    let name: String, kind: Filter.Kind, freq: Double, q: Double
    let center: Double, coarse: Double, fine: Double
    var range: ClosedRange<Double> { (center - coarse - fine)...(center + coarse + fine) }
}

struct Filter {
    enum Kind { case lowShelf, peak }
    let kind: Kind, freq: Double, gain: Double, q: Double

    /// RBJ cookbook biquad: b0 b1 b2 a1 a2, normalised.
    func coefficients(_ fs: Double) -> [Double] {
        let A = pow(10, gain / 40), w = 2 * Double.pi * min(freq, fs * 0.45) / fs, c = cos(w), al = sin(w) / (2 * q)
        let b: [Double], a: [Double]
        switch kind {
        case .peak:
            b = [1 + al * A, -2 * c, 1 - al * A]; a = [1 + al / A, -2 * c, 1 - al / A]
        case .lowShelf:
            let s = 2 * sqrt(A) * al
            b = [A * (A + 1 - (A - 1) * c + s), 2 * A * (A - 1 - (A + 1) * c), A * (A + 1 - (A - 1) * c - s)]
            a = [A + 1 + (A - 1) * c + s, -2 * (A - 1 + (A + 1) * c), A + 1 + (A - 1) * c - s]
        }
        return [b[0] / a[0], b[1] / a[0], b[2] / a[0], a[1] / a[0], a[2] / a[0]]
    }

    func decibels(at f: Double, _ fs: Double = 48000) -> Double {
        let k = coefficients(fs), w = 2 * Double.pi * f / fs
        func power(_ x: Double, _ y: Double, _ z: Double) -> Double {
            let re = x + y * cos(w) + z * cos(2 * w), im = y * sin(w) + z * sin(2 * w); return re * re + im * im
        }
        return 10 * log10(power(k[0], k[1], k[2]) / power(1, k[3], k[4]))
    }
}

/// HD 6XX tuning. The centres and fixed filters are a least-squares fit of oratory1990's HD 6XX
/// measurement to the Harman 2018 over-ear target (0.7 dB weighted RMS error).
enum HD6XX {
    static let axes = [
        Axis(name: "Bass",   kind: .lowShelf, freq: 95,   q: 0.7, center: 5.5,  coarse: 2.5,  fine: 1.0),
        Axis(name: "Warmth", kind: .peak,     freq: 200,  q: 0.7, center: -2.5, coarse: 1.75, fine: 0.75),
        Axis(name: "Vocals", kind: .peak,     freq: 3000, q: 1.2, center: -1.5, coarse: 1.75, fine: 0.75),
        Axis(name: "Treble", kind: .peak,     freq: 8500, q: 1.1, center: 3.0,  coarse: 2.25, fine: 1.0),
    ]
    static let fixed = [Filter(kind: .peak, freq: 1216, gain: -1.5, q: 2.1),
                        Filter(kind: .peak, freq: 2160, gain: 1.6, q: 2.5)]
    static let centers = axes.map(\.center)

    static func filters(_ g: [Double]) -> [Filter] {
        zip(axes, g).map { Filter(kind: $0.kind, freq: $0.freq, gain: $1, q: $0.q) } + fixed
    }

    private static let grid = (0..<240).map { 20 * pow(2, Double($0) / 24) }.filter { $0 < 20000 }
    /// K-weighting over the average spectrum of modern music: how much each band contributes to perceived loudness.
    private static let weight: [Double] = grid.map { f in
        let music = (f < 45 ? 12 * log2(f / 45) : 0) - (f > 1000 ? 3 * log2(f / 1000) : 0)
        let highPass = 20 * log10(f * f / (f * f + 38 * 38)), shelf = 4 / (1 + pow(1500 / f, 4))
        return pow(10, (music + highPass + shelf) / 10)
    }
    private static func response(_ g: [Double]) -> [Double] {
        let fs = filters(g); return grid.map { f in fs.reduce(0) { $0 + $1.decibels(at: f) } }
    }
    /// Loudness change this tuning causes, in dB.
    static func loudness(_ g: [Double]) -> Double {
        let r = response(g)
        return 10 * log10(zip(weight, r).reduce(0) { $0 + $1.0 * pow(10, $1.1 / 10) } / weight.reduce(0, +))
    }
    static func peak(_ g: [Double]) -> Double { max(0, response(g).max()!) }

    /// Constant loudness target that lets every tuning reachable in the picks play without clipping.
    static let sessionLevel: Double = {
        var worst = 0.0
        for m in 0..<16 {
            let g = axes.enumerated().map { (m >> $0) & 1 == 1 ? $1.range.upperBound : $1.range.lowerBound }
            worst = max(worst, peak(g) - loudness(g))
        }
        return -worst
    }()
    static func matchedTrim(_ g: [Double], level: Double = sessionLevel) -> Double { level - loudness(g) }

    static func params(_ filters: [Filter], trim: Double, fs: Double) -> EQParams {
        var p = EQParams(); p.n = Int32(filters.count); p.gain = Float(pow(10, trim / 20))
        withUnsafeMutableBytes(of: &p.c) { raw in
            let d = raw.bindMemory(to: Double.self)
            for (i, f) in filters.enumerated() { for (j, v) in f.coefficients(fs).enumerated() { d[i * 5 + j] = v } }
        }
        return p
    }

    // MARK: Export
    static func parametricText(_ g: [Double]) -> String {
        let head = String(format: "Preamp: %.1f dB\n", -peak(g))
        return head + filters(g).enumerated().map { i, f in
            String(format: "Filter %d: ON %@ Fc %.0f Hz Gain %.1f dB Q %.2f\n", i + 1, f.kind == .peak ? "PK" : "LSC", f.freq, f.gain, f.q)
        }.joined()
    }
    static func eqMacPreset(_ g: [Double]) -> Data {
        let bands: [[String: Any]] = filters(g).map {
            ["frequency": $0.freq, "gain": ($0.gain * 100).rounded() / 100, "bypass": false, "type": $0.kind == .peak ? 0 : 9,
             "bandwidth": (2 / log(2) * asinh(1 / (2 * $0.q)) * 1000).rounded() / 1000]
        }
        let preset: [String: Any] = ["id": UUID().uuidString, "name": "HD 6XX Earshot", "isDefault": false, "groups": [],
                                     "global": -peak(g), "bands": bands]
        return try! JSONSerialization.data(withJSONObject: [preset], options: [.prettyPrinted, .sortedKeys])
    }
}

/// The eight picks: a wide pass over every axis, then a narrow one around each answer.
struct Session {
    struct Round { let axis: Int, fine: Bool }
    private(set) var values = HD6XX.centers
    private(set) var queue = (0..<4).map { Round(axis: $0, fine: false) } + (0..<4).map { Round(axis: $0, fine: true) }
    private(set) var index = 0
    private(set) var flipped = Bool.random()
    private var past: [(values: [Double], queue: [Round], index: Int, flipped: Bool)] = []

    var finished: Bool { index >= queue.count }
    var round: Round { queue[min(index, queue.count - 1)] }
    var canUndo: Bool { !past.isEmpty }

    /// side 0 = left, 1 = right. Which side has more is random, so position can't bias the choice.
    func option(_ side: Int) -> [Double] {
        let a = HD6XX.axes[round.axis], step = round.fine ? a.fine : a.coarse
        var v = values; v[round.axis] += (side == 1) != flipped ? step : -step
        return v
    }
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
