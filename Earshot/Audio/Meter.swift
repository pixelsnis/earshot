import Accelerate
import Foundation

/// Live spectrum of what you are hearing, as a few smoothed bars.
final class Meter: ObservableObject {
    static let bars = 15
    @Published private(set) var levels = [CGFloat](repeating: 0, count: bars)
    private let engine: AudioEngine, n = 2048
    private let fft = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 2048, isHalfWindow: false)
    private var timer: Timer?

    init(_ e: AudioEngine) { engine = e }
    func run(_ on: Bool) {
        timer?.invalidate(); timer = nil
        guard on else { return }
        let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func update() {
        var next = [CGFloat](repeating: 0, count: Self.bars)
        if engine.phase != .idle {
            var x = [Float](repeating: 0, count: n); eng_copy_recent(engine.dsp, &x, Int32(n)); vDSP.multiply(x, window, result: &x)
            var re = [Float](repeating: 0, count: n / 2), im = re, power = re
            re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
                var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                x.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(n / 2)) }
                fft.forward(input: s, output: &s); vDSP.squareMagnitudes(s, result: &power)
            } }
            let hz = Float(engine.sampleRate) / Float(n)
            for b in 0..<Self.bars {
                let lo = 40 * pow(2, Float(b) * 8.4 / Float(Self.bars)), hi = lo * pow(2, 8.4 / Float(Self.bars))
                let i = max(1, Int(lo / hz)), j = min(n / 2 - 1, max(i, Int(hi / hz)))
                let sum = power[i...j].reduce(0, +) / Float(n * n)
                next[b] = CGFloat(min(1, max(0, (10 * log10(sum + 1e-12) + 58 + Float(b) * 0.9) / 48)))
            }
        }
        let new = zip(levels, next).map { old, x in x > old ? old + (x - old) * 0.6 : old + (x - old) * 0.18 }
        if zip(new, levels).contains(where: { abs($0 - $1) > 0.002 }) { levels = new }
    }
}
