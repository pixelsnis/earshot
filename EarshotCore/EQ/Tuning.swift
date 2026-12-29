import Foundation

/// Everything needed to correct one headphone towards one target. Saved whole inside each profile,
/// so a later update to the data or the fitting never changes a sound somebody already likes.
struct Tuning: Codable, Equatable {
    var headphone: String, source: String?, rig: String?
    var target: String?                         // nil: no measurement, so there is nothing to correct towards
    var centers: [Double], fixed: [Filter]      // the four adjustable gains that hit the target, plus extra corrections
    var stock: [Double]?, reference: [Double]?  // dB on Tuning.freqs, levelled to 0 between 300 Hz and 1 kHz
    var version: Int?                           // nil: saved by Earshot 1.0, which had other filters
    static let current = 2
    var axes: [Axis] { version == nil ? Axis.first : Axis.all }

    static let freqs: [Double] = (0...120).map { 20 * pow(1000, Double($0) / 120) }

    init(headphone: String, source: String? = nil, rig: String? = nil, target: String? = nil, centers: [Double] = [0, 0, 0, 0], fixed: [Filter] = [.rumble], stock: [Double]? = nil, reference: [Double]? = nil) {
        self.headphone = headphone; self.source = source; self.rig = rig; self.target = target
        self.centers = centers; self.fixed = fixed; self.stock = stock; self.reference = reference; version = Self.current
    }
    /// Fits the correction from a measurement to a target.
    init(headphone: String, source: String?, rig: String, stock: [Double], target: Target) {
        self.init(headphone: headphone, source: source, rig: rig, target: target.name, stock: stock, reference: target.curve)
        // Treble is corrected by a filter of its own, so that the listener's treble is purely a matter of taste.
        var f = Self.correction + [FitFilter](repeating: FitFilter(), count: 3)
        let n = fit_tuning(Self.freqs, zip(target.curve, stock).map(-), Int32(Self.freqs.count), &f, Self.lowest, Self.highest, 3, nil)
        func rounded(_ v: Double, _ steps: Double) -> Double { (v * steps).rounded() / steps }
        centers = f[..<3].map { rounded($0.gain, 10) } + [0]
        let rest: [Filter] = f[3..<Int(n)].map { Filter(kind: .peak, freq: $0.freq.rounded(), gain: rounded($0.gain, 10), q: rounded($0.q, 100)) }
        fixed = [.rumble] + rest.filter { $0.gain != 0 }.sorted { $0.freq < $1.freq }
    }
    private static let correction = Axis.all[..<3].map { FitFilter(kind: $0.kind.code, freq: $0.freq, gain: 0, q: $0.q) } + [FitFilter(kind: 0, freq: 8500, gain: 0, q: 1.1)]
    private static let lowest = [-8.0, -8, -8, -8], highest = [8.0, 6, 6, 2]     // how far the correction may go

    func range(_ i: Int) -> ClosedRange<Double> { (centers[i] - axes[i].reach)...(centers[i] + axes[i].reach) }
    func filters(_ g: [Double]) -> [Filter] { zip(axes, g).map { Filter(kind: $0.kind, freq: $0.freq, gain: $1, q: $0.q) } + fixed }

    /// The headphone plus these filters, levelled like the other curves so the shapes compare fairly.
    func heard(_ filters: [Filter]) -> [Double] {
        let eq = Filter.response(filters, at: Self.freqs)
        let mids = zip(Self.freqs, eq).filter { (300...1000).contains($0.0) }.map(\.1)
        let level = mids.reduce(0, +) / Double(mids.count)
        return zip(stock ?? [Double](repeating: 0, count: eq.count), eq).map { $0 + $1 - level }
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
    /// Without the rumble filter: nobody hears it, and many apps can't read one that low.
    private func exported(_ g: [Double]) -> [Filter] { filters(g).filter { $0.kind != .highPass } }
    /// The room other apps have to leave. Earshot itself may play quieter, to keep comparisons fair.
    func preamp(_ g: [Double]) -> Double { 0 - max(0, Filter.response(exported(g), at: Self.grid).max()!) }
    func parametricText(_ g: [Double]) -> String {
        let head = String(format: "Preamp: %.1f dB\n", preamp(g))
        return head + exported(g).enumerated().map { i, f in
            String(format: "Filter %d: ON %@ Fc %.0f Hz Gain %.1f dB Q %.2f\n", i + 1, f.kind == .peak ? "PK" : f.kind == .lowShelf ? "LSC" : "HSC", f.freq, f.gain, f.q)
        }.joined()
    }
    func eqMacPreset(_ g: [Double], name: String) -> Data {
        let bands: [[String: Any]] = exported(g).map {
            ["frequency": $0.freq, "gain": ($0.gain * 100).rounded() / 100, "bypass": false, "type": $0.kind == .peak ? 0 : $0.kind == .lowShelf ? 9 : 10,
             "bandwidth": (2 / log(2) * asinh(1 / (2 * $0.q)) * 1000).rounded() / 1000]
        }
        let preset: [String: Any] = ["id": UUID().uuidString, "name": name + " Earshot", "isDefault": false, "groups": [],
                                     "global": preamp(g), "bands": bands]
        return try! JSONSerialization.data(withJSONObject: [preset], options: [.prettyPrinted, .sortedKeys])
    }
}
