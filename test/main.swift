import Foundation
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what); if !ok { failures += 1 } }
let N = 48000

func run(_ e: OpaquePointer, _ x: [Float]) -> [Float] {
    var l = [Float](repeating: 0, count: x.count), r = l
    for i in stride(from: 0, to: x.count, by: 512) { let n = min(512, x.count - i)
        x.withUnsafeBufferPointer { p in l.withUnsafeMutableBufferPointer { a in r.withUnsafeMutableBufferPointer { b in
            eng_process(e, p.baseAddress! + i, p.baseAddress! + i, 1, a.baseAddress! + i, b.baseAddress! + i, 1, Int32(n)) } } } }
    return l
}
func sine(_ f: Double, _ a: Double, _ n: Int = N, _ fs: Double = 48000) -> [Float] { (0..<n).map { Float(a * sin(2 * .pi * f * Double($0) / fs)) } }
func rms(_ x: ArraySlice<Float>) -> Double { sqrt(x.reduce(0) { $0 + Double($1) * Double($1) } / Double(x.count)) }

// 1. measured response equals the design, at both common sample rates
for fs in [44100.0, 48000, 96000] {
    var worst = 0.0
    for g in [HD6XX.centers, HD6XX.axes.map { $0.range.upperBound }, HD6XX.axes.map { $0.range.lowerBound }] {
        for f in [30.0, 60, 95, 200, 500, 1216, 2160, 3000, 8500, 12000] {
            let e = eng_new()!; eng_reset(e, fs, false); var p = HD6XX.params(HD6XX.filters(g), trim: -10, fs: fs); eng_set(e, &p)
            let y = run(e, sine(f, 0.1, N * 2, fs))
            let got = 20 * log10(rms(y[N...]) / rms(sine(f, 0.1, N * 2, fs)[N...]))
            worst = max(worst, abs(got - (HD6XX.filters(g).reduce(-10) { $0 + $1.decibels(at: f, fs) })))
        }
    }
    check(worst < 0.05, "response matches design at \(Int(fs)) Hz (worst \(String(format: "%.3f", worst)) dB)")
}

// 2. switching A/B does not click: no sample jump beyond what the tone itself makes
let e = eng_new()!; var a = HD6XX.params(HD6XX.filters([8, -4, -3, 5]), trim: -8, fs: 48000), b = HD6XX.params(HD6XX.filters([3, -1, 0, 1]), trim: -8, fs: 48000)
eng_set(e, &a); _ = run(e, sine(60, 0.5))
var y: [Float] = []; let tone = sine(60, 0.5, N)
for k in 0..<20 { if k % 2 == 0 { eng_set(e, &b) } else { eng_set(e, &a) }; y += run(e, Array(tone[(k * 2400)..<((k + 1) * 2400)])) }
let jump = zip(y, y.dropFirst()).map { abs($1 - $0) }.max()!
let allowed: Double = 2 * Double.pi * 60 / 48000 * 0.5 * 1.15
check(Double(jump) < allowed, "no click on switching (largest step \(jump))")

// 3. every pick path: valid result, loudness matched, headroom respected
var paths = 0, bad = 0, worstMatch = 0.0, worstPeak = -99.0
func walk(_ s: Session) {
    if s.finished { paths += 1; for (v, x) in zip(s.values, HD6XX.axes) where !(x.range.lowerBound - 1e-9...x.range.upperBound + 1e-9).contains(v) { bad += 1 }; return }
    if paths % 97 == 0 { for o in [s.option(0), s.option(1)] {
        let t = HD6XX.matchedTrim(o)
        worstMatch = max(worstMatch, abs(HD6XX.loudness(o) + t - HD6XX.sessionLevel)); worstPeak = max(worstPeak, HD6XX.peak(o) + t) } }
    for c in [0, 1, nil] as [Int?] { var n = s; n.pick(c); walk(n) }
}
walk(Session())
check(bad == 0, "\(paths) pick paths all end in range")
check(worstMatch < 0.01, "options loudness matched (model)"); check(worstPeak <= 0.05, "headroom: peak gain \(String(format: "%.2f", worstPeak)) dB, level \(String(format: "%.1f", HD6XX.sessionLevel)) dB")

// 4. loudness match holds on real noise with a music-like spectrum, measured independently through the DSP
func kpower(_ x: [Float]) -> Double { // BS.1770 K-weighting at 48 kHz
    var z = [Double](repeating: 0, count: 4), s = 0.0
    for v in x { var i = Double(v)
        var o = 1.53512485958697 * i + z[0]; z[0] = -2.69169618940638 * i + 1.69065929318241 * o + z[1]; z[1] = 1.19839281085285 * i - 0.73248077421585 * o; i = o
        o = i + z[2]; z[2] = -2 * i + 1.99004745483398 * o + z[3]; z[3] = i - 0.99007225036621 * o; s += o * o }
    return 10 * log10(s / Double(x.count))
}
var pink = [Float](), bq = [Double](repeating: 0, count: 7), srand = SystemRandomNumberGenerator()
for _ in 0..<(N * 8) { let w = Double.random(in: -1...1, using: &srand)
    bq[0] = 0.99886 * bq[0] + w * 0.0555179; bq[1] = 0.99332 * bq[1] + w * 0.0750759; bq[2] = 0.969 * bq[2] + w * 0.153852
    bq[3] = 0.8665 * bq[3] + w * 0.3104856; bq[4] = 0.55 * bq[4] + w * 0.5329522; bq[5] = -0.7616 * bq[5] - w * 0.016898
    pink.append(Float((bq[0...5].reduce(0, +) + bq[6] + w * 0.5362) * 0.03)); bq[6] = w * 0.115926 }
var spread = 0.0
for i in 0..<4 { var lo = HD6XX.centers, hi = lo; lo[i] -= HD6XX.axes[i].coarse; hi[i] += HD6XX.axes[i].coarse
    let l = [lo, hi].map { g -> Double in let e = eng_new()!; var p = HD6XX.params(HD6XX.filters(g), trim: HD6XX.matchedTrim(g), fs: 48000); eng_set(e, &p); return kpower(Array(run(e, pink)[4800...])) }
    print("     \(HD6XX.axes[i].name): \(String(format: "%+.2f", l[1] - l[0])) dB"); spread = max(spread, abs(l[1] - l[0])) }
check(spread < 1, "widest A/B pairs within 1 dB on pink noise")

// 5. limiter: full scale in, never above full scale out
let e2 = eng_new()!; var hot = HD6XX.params(HD6XX.filters(HD6XX.axes.map { $0.range.upperBound }), trim: 6, fs: 48000); eng_set(e2, &hot)
check(run(e2, sine(40, 1)).map(abs).max()! <= 1, "limiter holds full scale")
print(HD6XX.parametricText(HD6XX.centers)); exit(failures == 0 ? 0 : 1)
