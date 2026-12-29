import Foundation

/// One adjustable part of the sound. Everything the listener can influence is one of these four.
struct Axis {
    let name: String, kind: Filter.Kind, freq: Double, q: Double
    let step: Double                            // how far one pick moves it
    let reach: Double                           // how far from the target picks and sliders can go

    static let all = [
        Axis(name: "Bass",   kind: .lowShelf,  freq: 95,   q: 0.7, step: 2,   reach: 6),
        Axis(name: "Warmth", kind: .peak,      freq: 200,  q: 0.7, step: 1.5, reach: 4.5),
        Axis(name: "Vocals", kind: .peak,      freq: 3000, q: 1.2, step: 1.5, reach: 4.5),
        Axis(name: "Treble", kind: .highShelf, freq: 7000, q: 0.7, step: 1.5, reach: 4.5),
    ]
    /// Sounds saved by Earshot 1.0 keep the filters and slider lengths they were made with.
    static let first = [
        Axis(name: "Bass",   kind: .lowShelf, freq: 95,   q: 0.7, step: 2.5,  reach: 3.5),
        Axis(name: "Warmth", kind: .peak,     freq: 200,  q: 0.7, step: 1.75, reach: 2.5),
        Axis(name: "Vocals", kind: .peak,     freq: 3000, q: 1.2, step: 1.75, reach: 2.5),
        Axis(name: "Treble", kind: .peak,     freq: 8500, q: 1.1, step: 2.25, reach: 3.25),
    ]
}

struct Filter: Codable, Equatable {
    enum Kind: String, Codable {
        case peak, lowShelf, highShelf, highPass
        /// The same kind for the C code.
        var code: Int32 { switch self { case .peak: 0; case .lowShelf: 1; case .highShelf: 2; case .highPass: 3 } }
    }
    let kind: Kind, freq: Double, gain: Double, q: Double

    /// Takes out what is too low to hear, so boosted bass doesn't spend headroom and driver travel on it.
    static let rumble = Filter(kind: .highPass, freq: 12, gain: 0, q: 0.71)

    /// RBJ cookbook biquad: b0 b1 b2 a1 a2, normalised.
    func coefficients(_ fs: Double) -> [Double] {
        let A = pow(10, gain / 40), w = 2 * Double.pi * min(freq, fs * 0.45) / fs, c = cos(w), al = sin(w) / (2 * q), s = 2 * sqrt(A) * al
        let b: [Double], a: [Double]
        switch kind {
        case .peak:
            b = [1 + al * A, -2 * c, 1 - al * A]; a = [1 + al / A, -2 * c, 1 - al / A]
        case .lowShelf:
            b = [A * (A + 1 - (A - 1) * c + s), 2 * A * (A - 1 - (A + 1) * c), A * (A + 1 - (A - 1) * c - s)]
            a = [A + 1 + (A - 1) * c + s, -2 * (A - 1 + (A + 1) * c), A + 1 + (A - 1) * c - s]
        case .highShelf:
            b = [A * (A + 1 + (A - 1) * c + s), -2 * A * (A - 1 + (A + 1) * c), A * (A + 1 + (A - 1) * c - s)]
            a = [A + 1 - (A - 1) * c + s, 2 * (A - 1 - (A + 1) * c), A + 1 - (A - 1) * c - s]
        case .highPass:
            b = [(1 + c) / 2, -(1 + c), (1 + c) / 2]; a = [1 + al, -2 * c, 1 - al]
        }
        return [b[0] / a[0], b[1] / a[0], b[2] / a[0], a[1] / a[0], a[2] / a[0]]
    }

    static func response(_ filters: [Filter], at freqs: [Double], fs: Double = 48000) -> [Double] {
        let f = filters.map { FitFilter(kind: $0.kind.code, freq: $0.freq, gain: $0.gain, q: $0.q) }
        var out = [Double](repeating: 0, count: freqs.count)
        fit_response(f, Int32(f.count), freqs, Int32(freqs.count), fs, &out)
        return out
    }
}
