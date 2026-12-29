import Foundation

/// How loud an EQ makes the music. Louder almost always seems better, so everything that gets compared is levelled with this.
extension Tuning {
    static let grid = (0..<240).map { 20 * pow(2, Double($0) / 24) }.filter { $0 < 20000 }
    /// K-weighting: how much each frequency adds to perceived loudness.
    private static let ear: [Double] = grid.map { f in
        let highPass = 20 * log10(f * f / (f * f + 38 * 38)), shelf = 4 / (1 + pow(1500 / f, 4))
        return pow(10, (highPass + shelf) / 10)
    }
    /// The average spectrum of modern music, as heard.
    private static let average = heard(grid.map { f in pow(10, ((f < 45 ? 12 * log2(f / 45) : 0) - (f > 1000 ? 3 * log2(f / 1000) : 0)) / 10) })!
    private static func heard(_ music: [Double]) -> [Double]? {
        let v = zip(music, ear).map(*), sum = v.reduce(0, +)
        return sum > 0 && sum.isFinite ? v.map { $0 / sum } : nil
    }

    /// Sorts a power spectrum, one value every hz, into the steps of grid.
    static func song(_ power: [Double], hz: Double) -> [Double] {
        grid.map { f in
            let lo = f * pow(2, -1.0 / 48) / hz, hi = f * pow(2, 1.0 / 48) / hz
            let i = Int(lo.rounded(.up)), j = min(Int(hi), power.count - 1)
            if i <= j { return power[i...j].reduce(0, +) / Double(j - i + 1) * (hi - lo) }
            let at = f / hz, k = Int(at)                    // bass: the steps are finer than the spectrum
            return k + 1 < power.count ? (power[k] + (power[k + 1] - power[k]) * (at - Double(k))) * (hi - lo) : 0
        }
    }

    /// What each step of grid adds to the loudness of this song, or of music in general, on this headphone.
    private func shares(_ song: [Double]?) -> [Double] {
        var v = Self.average
        // Some average music stays in, so a bare intro can't throw the match off once the song gets going.
        if let song, let s = Self.heard(song) { v = zip(v, s).map { 0.2 * $0 + 0.8 * $1 } }
        guard let stock, let reference else { return v }
        return zip(v, Self.grid).map { share, f in
            let x = log(f / 20) / log(1000) * Double(stock.count - 1), k = min(Int(x), stock.count - 2), t = x - Double(k)
            let off = (stock[k] - reference[k]) * (1 - t) + (stock[k + 1] - reference[k + 1]) * t
            return share * pow(10, off / 10)
        }
    }
    /// Loudness change these gains, or any other filters on this headphone, cause in dB.
    func loudness(_ g: [Double], song: [Double]? = nil) -> Double { loudness(of: filters(g), song: song) }
    func loudness(of filters: [Filter], song: [Double]? = nil) -> Double {
        let r = Filter.response(filters, at: Self.grid), v = shares(song)
        return 10 * log10(zip(v, r).reduce(0) { $0 + $1.0 * pow(10, $1.1 / 10) } / v.reduce(0, +))
    }
    func peak(_ g: [Double]) -> Double { max(0, Filter.response(filters(g), at: Self.grid).max()!) }

    /// Loudness that leaves room for one step from the target on any part. A session turns down a little if someone goes further,
    /// because room for every extreme at once would make everybody's music much quieter.
    func sessionLevel() -> Double {
        axes.indices.reduce(min(0, loudness(centers) - peak(centers))) { level, i in
            [-axes[i].step, axes[i].step].reduce(level) { var g = centers; g[i] += $1; return min($0, loudness(g) - peak(g)) }
        }
    }
}
