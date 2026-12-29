import Accelerate
import Foundation

/// Live spectrum of what you are hearing: a few smoothed bars to look at, and the song so far to match loudness with.
final class Meter: ObservableObject {
    static let bars = 15
    @Published private(set) var moving = false      // nothing has to be drawn again while this is off
    private var levels = [CGFloat](repeating: 0, count: bars), before = [CGFloat](repeating: 0, count: bars), changed = Date.distantPast
    private static let step = 1.0 / 30
    private let engine: AudioEngine
    private let quick = Spectrum(log2n: 11), fine = Spectrum(log2n: 12)     // the bars have to be fast, bass needs detail
    private var average: [Double] = [], heard = 0, turn = 0
    private var timer: Timer?

    init(_ e: AudioEngine) { engine = e }
    func run(_ on: Bool) {
        timer?.invalidate(); timer = nil
        guard on else { moving = false; return }
        average = []; heard = 0
        let t = Timer(timeInterval: Self.step, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func update() {
        var next = [CGFloat](repeating: 0, count: Self.bars)
        if engine.phase != .idle {
            let n = quick.n, power = quick.power(engine)
            let hz = Float(engine.sampleRate) / Float(n)
            for b in 0..<Self.bars {
                let lo = 40 * pow(2, Float(b) * 8.4 / Float(Self.bars)), hi = lo * pow(2, 8.4 / Float(Self.bars))
                let i = max(1, Int(lo / hz)), j = min(n / 2 - 1, max(i, Int(hi / hz)))
                let sum = power[i...j].reduce(0, +) / Float(n * n)
                next[b] = CGFloat(min(1, max(0, (10 * log10(sum + 1e-12) + 58 + Float(b) * 0.9) / 48)))
            }
            turn += 1
            if turn % 4 == 0 { listen() }
        }
        let new = zip(levels, next).map { old, x in x > old ? old + (x - old) * 0.6 : old + (x - old) * 0.18 }
        let move = zip(new, levels).contains { abs($0 - $1) > 0.002 }
        before = levels; changed = Date()
        if move { levels = new }
        if move != moving { moving = move }
    }
    /// The bars between two measurements, so they move as smoothly as the display can show.
    func levels(at now: Date) -> [CGFloat] {
        guard moving else { return levels }
        let k = min(1, max(0, now.timeIntervalSince(changed) / Self.step))
        return zip(before, levels).map { $0 + ($1 - $0) * k }
    }

    /// The spectrum of the last ten seconds or so. nil until there is enough music to tell.
    var song: [Double]? { heard < 22 ? nil : Tuning.song(average, hz: engine.sampleRate / Double(fine.n)) }
    private func listen() {
        var power = fine.power(engine).map(Double.init); power[0] = 0
        guard power.reduce(0, +) / Double(fine.n * fine.n) > 1e-7 else { return }       // a pause is not part of the song
        average = average.isEmpty ? power : zip(average, power).map { $0 + ($1 - $0) * 0.014 }
        heard += 1
    }
}

private final class Spectrum {
    let n: Int
    private let fft: vDSP.FFT<DSPSplitComplex>, window: [Float]
    init(log2n: vDSP_Length) {
        n = 1 << log2n; fft = vDSP.FFT(log2n: log2n, radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
    }
    /// Power of the newest n samples, before the EQ.
    func power(_ engine: AudioEngine) -> [Float] {
        var x = [Float](repeating: 0, count: n); eng_copy_recent(engine.dsp, &x, Int32(n)); vDSP.multiply(x, window, result: &x)
        var re = [Float](repeating: 0, count: n / 2), im = re, power = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            x.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(n / 2)) }
            fft.forward(input: s, output: &s); vDSP.squareMagnitudes(s, result: &power)
        } }
        return power
    }
}
