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
