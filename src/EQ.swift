import Foundation

/// One adjustable part of the sound. Everything the listener can influence is one of these four.
struct Axis {
    let name: String, kind: Filter.Kind, freq: Double, q: Double
    let coarse: Double, fine: Double            // steps either side in the two rounds of picks
    let lowest: Double, highest: Double         // how far the automatic correction may go

    static let all = [
        Axis(name: "Bass",   kind: .lowShelf, freq: 95,   q: 0.7, coarse: 2.5,  fine: 1.0,  lowest: -8, highest: 8),
        Axis(name: "Warmth", kind: .peak,     freq: 200,  q: 0.7, coarse: 1.75, fine: 0.75, lowest: -8, highest: 6),
        Axis(name: "Vocals", kind: .peak,     freq: 3000, q: 1.2, coarse: 1.75, fine: 0.75, lowest: -8, highest: 6),
        Axis(name: "Treble", kind: .peak,     freq: 8500, q: 1.1, coarse: 2.25, fine: 1.0,  lowest: -8, highest: 5),
    ]
}

struct Filter: Codable, Equatable {
    enum Kind: String, Codable { case lowShelf, peak }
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

    static func response(_ filters: [Filter], at freqs: [Double], fs: Double = 48000) -> [Double] {
        let f = filters.map { FitFilter(kind: $0.kind == .peak ? 0 : 1, freq: $0.freq, gain: $0.gain, q: $0.q) }
        var out = [Double](repeating: 0, count: freqs.count)
        fit_response(f, Int32(f.count), freqs, Int32(freqs.count), fs, &out)
        return out
    }
}

/// Everything needed to correct one headphone towards one target. Saved whole inside each profile,
/// so a later update to the data or the fitting never changes a sound somebody already likes.
struct Tuning: Codable, Equatable {
    var headphone: String, source: String?, rig: String?
    var target: String?                         // nil: no measurement, so there is nothing to correct towards
    var centers: [Double], fixed: [Filter]      // the four adjustable gains that hit the target, plus extra corrections
    var stock: [Double]?, reference: [Double]?  // dB on Tuning.freqs, levelled to 0 between 300 Hz and 1 kHz

    static let freqs: [Double] = (0...120).map { 20 * pow(1000, Double($0) / 120) }

    init(headphone: String, source: String? = nil, rig: String? = nil, target: String? = nil, centers: [Double] = [0, 0, 0, 0], fixed: [Filter] = [], stock: [Double]? = nil, reference: [Double]? = nil) {
        self.headphone = headphone; self.source = source; self.rig = rig; self.target = target
        self.centers = centers; self.fixed = fixed; self.stock = stock; self.reference = reference
    }
    /// Fits the correction from a measurement to a target.
    init(headphone: String, source: String?, rig: String, stock: [Double], target: Target) {
        self.init(headphone: headphone, source: source, rig: rig, target: target.name, stock: stock, reference: target.curve)
        var f = Axis.all.map { FitFilter(kind: $0.kind == .peak ? 0 : 1, freq: $0.freq, gain: 0, q: $0.q) } + [FitFilter](repeating: FitFilter(), count: 3)
        let n = fit_tuning(Self.freqs, zip(target.curve, stock).map(-), Int32(Self.freqs.count), &f, Axis.all.map(\.lowest), Axis.all.map(\.highest), 3, nil)
        centers = f[..<4].map { ($0.gain * 10).rounded() / 10 }
        fixed = f[4..<Int(n)].map { Filter(kind: .peak, freq: $0.freq.rounded(), gain: ($0.gain * 10).rounded() / 10, q: ($0.q * 100).rounded() / 100) }
    }

    func range(_ i: Int) -> ClosedRange<Double> { let a = Axis.all[i]; return (centers[i] - a.coarse - a.fine)...(centers[i] + a.coarse + a.fine) }
    func filters(_ g: [Double]) -> [Filter] { zip(Axis.all, g).map { Filter(kind: $0.kind, freq: $0.freq, gain: $1, q: $0.q) } + fixed }

    /// The headphone plus these filters, levelled like the other curves so the shapes compare fairly.
    func heard(_ filters: [Filter]) -> [Double] {
        let eq = Filter.response(filters, at: Self.freqs)
        let mids = zip(Self.freqs, eq).filter { (300...1000).contains($0.0) }.map(\.1)
        let level = mids.reduce(0, +) / Double(mids.count)
        return zip(stock ?? [Double](repeating: 0, count: eq.count), eq).map { $0 + $1 - level }
    }

    // MARK: Loudness
    private static let grid = (0..<240).map { 20 * pow(2, Double($0) / 24) }.filter { $0 < 20000 }
    /// K-weighting over the average spectrum of modern music: how much each band contributes to perceived loudness.
    private static let weight: [Double] = grid.map { f in
        let music = (f < 45 ? 12 * log2(f / 45) : 0) - (f > 1000 ? 3 * log2(f / 1000) : 0)
        let highPass = 20 * log10(f * f / (f * f + 38 * 38)), shelf = 4 / (1 + pow(1500 / f, 4))
        return pow(10, (music + highPass + shelf) / 10)
    }
    /// Loudness change this tuning causes, in dB.
    func loudness(_ g: [Double]) -> Double {
        let r = Filter.response(filters(g), at: Self.grid)
        return 10 * log10(zip(Self.weight, r).reduce(0) { $0 + $1.0 * pow(10, $1.1 / 10) } / Self.weight.reduce(0, +))
    }
    func peak(_ g: [Double]) -> Double { max(0, Filter.response(filters(g), at: Self.grid).max()!) }

    /// Constant loudness that lets every sound reachable in the picks play without clipping.
    func sessionLevel() -> Double {
        -(0..<16).reduce(0.0) { worst, m in
            let g = (0..<4).map { (m >> $0) & 1 == 1 ? range($0).upperBound : range($0).lowerBound }
            return max(worst, peak(g) - loudness(g))
        }
    }

    static func params(_ filters: [Filter], trim: Double, fs: Double) -> EQParams {
        var p = EQParams(); p.n = Int32(filters.count); p.gain = Float(pow(10, trim / 20))
        withUnsafeMutableBytes(of: &p.c) { raw in
            let d = raw.bindMemory(to: Double.self)
            for (i, f) in filters.enumerated() { for (j, v) in f.coefficients(fs).enumerated() { d[i * 5 + j] = v } }
        }
        return p
    }

    // MARK: Export
    func parametricText(_ g: [Double]) -> String {
        let head = String(format: "Preamp: %.1f dB\n", 0 - peak(g))
        return head + filters(g).enumerated().map { i, f in
            String(format: "Filter %d: ON %@ Fc %.0f Hz Gain %.1f dB Q %.2f\n", i + 1, f.kind == .peak ? "PK" : "LSC", f.freq, f.gain, f.q)
        }.joined()
    }
    func eqMacPreset(_ g: [Double], name: String) -> Data {
        let bands: [[String: Any]] = filters(g).map {
            ["frequency": $0.freq, "gain": ($0.gain * 100).rounded() / 100, "bypass": false, "type": $0.kind == .peak ? 0 : 9,
             "bandwidth": (2 / log(2) * asinh(1 / (2 * $0.q)) * 1000).rounded() / 1000]
        }
        let preset: [String: Any] = ["id": UUID().uuidString, "name": name + " Earshot", "isDefault": false, "groups": [],
                                     "global": 0 - peak(g), "bands": bands]
        return try! JSONSerialization.data(withJSONObject: [preset], options: [.prettyPrinted, .sortedKeys])
    }
}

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
