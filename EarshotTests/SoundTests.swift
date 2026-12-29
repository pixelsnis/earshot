import XCTest

/// Reads the headphone data from the test bundle, which carries the same files as the app.
private let library = try! Library(Bundle(for: SoundTests.self).resourceURL!)
private let hd = library.tuning(find("Sennheiser HD 6XX"))
private let N = 48000

private func find(_ s: String) -> Headphone { library.search(s, limit: 1)[0] }
private func check(_ ok: Bool, _ what: String, line: UInt = #line) { XCTAssertTrue(ok, what, line: line) }
private func corner(_ t: Tuning, _ up: Bool) -> [Double] { (0..<4).map { up ? t.range($0).upperBound : t.range($0).lowerBound } }
private func render(_ e: OpaquePointer, _ x: [Float]) -> [Float] {
    var l = [Float](repeating: 0, count: x.count), r = l
    for i in stride(from: 0, to: x.count, by: 512) { let n = min(512, x.count - i)
        x.withUnsafeBufferPointer { p in l.withUnsafeMutableBufferPointer { a in r.withUnsafeMutableBufferPointer { b in
            eng_process(e, p.baseAddress! + i, p.baseAddress! + i, 1, a.baseAddress! + i, b.baseAddress! + i, 1, Int32(n)) } } } }
    return l
}
private func sine(_ f: Double, _ a: Double, _ n: Int = N, _ fs: Double = 48000) -> [Float] { (0..<n).map { Float(a * sin(2 * .pi * f * Double($0) / fs)) } }
private func rms(_ x: ArraySlice<Float>) -> Double { sqrt(x.reduce(0) { $0 + Double($1) * Double($1) } / Double(x.count)) }
private extension Filter { func decibels(at f: Double, _ fs: Double = 48000) -> Double { Filter.response([self], at: [f], fs: fs)[0] } }
private func kpower(_ x: [Float]) -> Double { // BS.1770 K-weighting at 48 kHz
    var z = [Double](repeating: 0, count: 4), s = 0.0
    for v in x { var i = Double(v)
        var o = 1.53512485958697 * i + z[0]; z[0] = -2.69169618940638 * i + 1.69065929318241 * o + z[1]; z[1] = 1.19839281085285 * i - 0.73248077421585 * o; i = o
        o = i + z[2]; z[2] = -2 * i + 1.99004745483398 * o + z[3]; z[3] = i - 0.99007225036621 * o; s += o * o }
    return 10 * log10(s / Double(x.count))
}

final class SoundTests: XCTestCase {
    /// Measured response equals the design, at both common sample rates.
    func testResponseMatchesDesign() {
        for fs in [44100.0, 48000, 96000] {
            var worst = 0.0
            for g in [hd.centers, corner(hd, true), corner(hd, false)] {
                for f in [30.0, 60, 95, 200, 500, 1216, 2160, 3000, 8500, 12000] {
                    let e = eng_new()!; eng_reset(e, fs, false); var p = Tuning.params(hd.filters(g), trim: -10, fs: fs); eng_set(e, &p)
                    let y = render(e, sine(f, 0.1, N * 2, fs))
                    let got = 20 * log10(rms(y[N...]) / rms(sine(f, 0.1, N * 2, fs)[N...]))
                    worst = max(worst, abs(got - (hd.filters(g).reduce(-10) { $0 + $1.decibels(at: f, fs) })))
                }
            }
            check(worst < 0.05, "response matches design at \(Int(fs)) Hz (worst \(String(format: "%.3f", worst)) dB)")
        }
    }

    /// Switching A/B does not click: no sample jump beyond what the tone itself makes.
    func testSwitchingDoesNotClick() {
        let e = eng_new()!; var a = Tuning.params(hd.filters([8, -4, -3, 5]), trim: -8, fs: 48000), b = Tuning.params(hd.filters([3, -1, 0, 1]), trim: -8, fs: 48000)
        eng_set(e, &a); _ = render(e, sine(60, 0.5))
        var y: [Float] = []; let tone = sine(60, 0.5, N)
        for k in 0..<20 { if k % 2 == 0 { eng_set(e, &b) } else { eng_set(e, &a) }; y += render(e, Array(tone[(k * 2400)..<((k + 1) * 2400)])) }
        let jump = zip(y, y.dropFirst()).map { abs($1 - $0) }.max()!
        let allowed: Double = 2 * Double.pi * 60 / 48000 * 0.5 * 1.15
        check(Double(jump) < allowed, "no click on switching (largest step \(jump))")
    }

    /// Every pick path: valid result, loudness matched, headroom respected.
    func testEveryPickPath() {
        var paths = 0, bad = 0, worstMatch = 0.0, worstPeak = -99.0
        func walk(_ s: Session) {
            if s.finished { paths += 1; for i in 0..<4 where !(s.tuning.range(i).lowerBound - 1e-9...s.tuning.range(i).upperBound + 1e-9).contains(s.values[i]) { bad += 1 }; return }
            if paths % 97 == 0 { for o in [s.option(0), s.option(1)] {
                worstMatch = max(worstMatch, abs(hd.loudness(o) + s.trim(o) - s.level)); worstPeak = max(worstPeak, hd.peak(o) + s.trim(o)) } }
            for c in [0, 1, nil] as [Int?] { var n = s; n.pick(c); walk(n) }
        }
        walk(Session(hd))
        check(bad == 0, "\(paths) pick paths all end in range")
        check(worstMatch < 0.01, "options loudness matched (model)"); check(worstPeak <= 0.05, "headroom: peak gain \(String(format: "%.2f", worstPeak)) dB")
    }

    /// Loudness match holds on real noise with a music-like spectrum, measured independently through the DSP.
    func testOptionsAreEquallyLoudOnPinkNoise() {
        var pink = [Float](), bq = [Double](repeating: 0, count: 7), srand = SystemRandomNumberGenerator()
        for _ in 0..<(N * 8) { let w = Double.random(in: -1...1, using: &srand)
            bq[0] = 0.99886 * bq[0] + w * 0.0555179; bq[1] = 0.99332 * bq[1] + w * 0.0750759; bq[2] = 0.969 * bq[2] + w * 0.153852
            bq[3] = 0.8665 * bq[3] + w * 0.3104856; bq[4] = 0.55 * bq[4] + w * 0.5329522; bq[5] = -0.7616 * bq[5] - w * 0.016898
            pink.append(Float((bq[0...5].reduce(0, +) + bq[6] + w * 0.5362) * 0.03)); bq[6] = w * 0.115926 }
        var spread = 0.0
        for i in 0..<4 { var lo = hd.centers, hi = lo; lo[i] -= Axis.all[i].coarse; hi[i] += Axis.all[i].coarse
            let l = [lo, hi].map { g -> Double in let e = eng_new()!; var p = Tuning.params(hd.filters(g), trim: -10 - hd.loudness(g), fs: 48000); eng_set(e, &p); return kpower(Array(render(e, pink)[4800...])) }
            print("     \(Axis.all[i].name): \(String(format: "%+.2f", l[1] - l[0])) dB"); spread = max(spread, abs(l[1] - l[0])) }
        check(spread < 1, "widest A/B pairs within 1 dB on pink noise")
    }

    /// Limiter: full scale in, never above full scale out.
    func testLimiterHoldsFullScale() {
        let e2 = eng_new()!; var hot = Tuning.params(hd.filters(corner(hd, true)), trim: 6, fs: 48000); eng_set(e2, &hot)
        check(render(e2, sine(40, 1)).map(abs).max()! <= 1, "limiter holds full scale")
    }

    /// Version 1 profiles keep their exact sound.
    func testOldProfilesStillOpen() {
        let old = Data(#"{"gains":[7,-1.5,-2.5,1.75],"deviceUID":"X","deviceName":"Scarlett","picks":[6.5,-1.5,-2.5,1.75]}"#.utf8)
        let before = [Filter(kind: .lowShelf, freq: 95, gain: 7, q: 0.7), Filter(kind: .peak, freq: 200, gain: -1.5, q: 0.7), Filter(kind: .peak, freq: 3000, gain: -2.5, q: 1.2),
                      Filter(kind: .peak, freq: 8500, gain: 1.75, q: 1.1), Filter(kind: .peak, freq: 1216, gain: -1.5, q: 2.1), Filter(kind: .peak, freq: 2160, gain: 1.6, q: 2.5)]
        let moved = Shelf.migrate(old, library)!, kept = try! JSONDecoder().decode(Shelf.self, from: JSONEncoder().encode(moved))
        check(kept == moved && kept.profile(on: "X")!.mine.filters == before && kept.profile(on: "X")!.picked.gains[0] == 6.5, "old profile migrates and survives saving")
        struct V2: Encodable { let id: UUID, name: String, gains: [Double], picks: [Double], tuning: Tuning }
        let v2 = try! JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(V2(id: UUID(), name: "Old", gains: [1, 2, 3, 4], picks: [4, 3, 2, 1], tuning: hd)))
        check(v2.picked.gains == [4, 3, 2, 1] && v2.mine.gains == [1, 2, 3, 4] && v2.target == hd && !v2.onTarget && v2.edited, "version 2.0 profile still opens")
        check(kept.profile(on: "Y") == nil && kept.profile(on: nil) == nil, "other outputs stay untouched")
    }

    /// Sounds saved under the previous app ID come along once, and never replace newer ones.
    func testSoundsFollowTheNewAppID() {
        let old = "earshot.tests.old", new = "earshot.tests.new", before = UserDefaults(suiteName: old)!, now = UserDefaults(suiteName: new)!
        defer { before.removePersistentDomain(forName: old); now.removePersistentDomain(forName: new) }
        before.removePersistentDomain(forName: old); now.removePersistentDomain(forName: new)
        PreviousAppID.bringSounds(to: now, from: old)
        check(now.data(forKey: "shelf") == nil, "nothing saved before, nothing copied")
        let mine = try! JSONEncoder().encode(Shelf(profiles: [Profile(name: "Mine", picked: Sound(tuning: hd, gains: hd.centers))], assigned: [:]))
        before.set(mine, forKey: "shelf"); before.set(Data([1]), forKey: "profile")
        PreviousAppID.bringSounds(to: now, from: old)
        check(now.data(forKey: "shelf") == mine && now.data(forKey: "profile") == Data([1]), "saved sounds come along")
        check(before.data(forKey: "shelf") == mine, "the old copy stays")
        now.set(Data([2]), forKey: "shelf"); PreviousAppID.bringSounds(to: now, from: old)
        check(now.data(forKey: "shelf") == Data([2]), "newer sounds are kept")
    }

    /// Search finds the obvious headphone, and nothing for nonsense.
    func testSearch() {
        for (q, want) in [("6xx", "Sennheiser HD 6XX"), ("hd6xx", "Sennheiser HD 6XX"), ("HD 6XX", "Sennheiser HD 6XX"), ("xm5 wh", "Sony WH-1000XM5"), ("airpods max", "Apple AirPods Max"), ("hd 600", "Sennheiser HD 600")] {
            check(library.search(q).first?.name == want, "search \(q): \(library.search(q).first?.name ?? "nothing")") }
        check(library.search("").isEmpty && library.search("zzzz").isEmpty && library.search("---").isEmpty, "no nonsense results")
        // the C search against the rules written out plainly, over real names cut and joined in many ways
        func squash(_ s: String) -> String { String(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "+" }) }
        let plainly = library.headphones.map { h in (h, squash(h.name), h.name.split { !$0.isLetter && !$0.isNumber }.map { squash(String($0)) }) }
        func slowSearch(_ text: String) -> [Int] {
            let whole = squash(text), words = text.split(whereSeparator: \.isWhitespace).map { squash(String($0)) }.filter { !$0.isEmpty }
            return plainly.compactMap { h, key, parts -> (Int, Headphone)? in
                if key == whole { return (0, h) }
                if key.contains(whole) { let tails = parts.indices.map { parts[$0...].joined() }; return (tails.contains(whole) ? 1 : tails.contains { $0.hasPrefix(whole) } ? 2 : 3, h) }
                return words.allSatisfy(key.contains) ? (4, h) : nil
            }.sorted { ($0.0, $0.1.name.count, $0.1.id) < ($1.0, $1.1.name.count, $1.1.id) }.prefix(6).map(\.1.id)
        }
        var asked = ["s", "a", "+", "e5+", "+ s", "hd 600", "600", "pro x", "anc off", "RØDE", "ecoute", "Tödi", "ø", "böhm b66", "(ANC Off)", "x-", "  hd   6 ", "日本"]
        for h in library.headphones where h.id % 97 == 0 || !h.name.utf8.allSatisfy({ $0 < 0x80 }) || (h.name.contains("+") && h.id % 5 == 0) {
            let w = h.name.split(separator: " ").map(String.init); asked += [h.name, String(h.name.suffix(6)), String(h.name.prefix(4)), w.last! + " " + w[0]] }
        let differ = asked.filter { library.search($0).map(\.id) != slowSearch($0) }
        check(differ.isEmpty, "\(asked.count) searches match the rules written plainly \(differ.prefix(5))")
        check(library.guess(device: "Sam’s AirPods Max").first?.name == "Apple AirPods Max" && library.guess(device: "Scarlett Solo USB").isEmpty, "guesses from the device name")
    }

    /// Every headphone with every target: finite, close to the target, within safe limits.
    func testEveryHeadphoneFits() {
        var count = 0, broken = 0, errors: [Double] = [], boosts: [Double] = [], quietest = 0.0, slowest = 0.0, rough: [(Double, String)] = []
        for h in library.headphones { let targets = library.targets(h.rig); if targets.isEmpty { broken += 1 }
            let stock = library.stock(h)
            for (k, target) in targets.enumerated() { if k > 0 && h.id % 5 != 0 { continue }
                let t0 = Date(), t = Tuning(headphone: h.name, source: h.source, rig: h.rig, stock: stock, target: target); slowest = max(slowest, Date().timeIntervalSince(t0)); count += 1
                let y = t.heard(t.filters(t.centers)), d = zip(zip(Tuning.freqs, y), target.curve).filter { (50...6500).contains($0.0.0) }.map { $0.0.1 - $0.1 }
                let mean = d.reduce(0, +) / Double(d.count), e = sqrt(d.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(d.count)), b = t.peak(t.centers)
                if !e.isFinite || !b.isFinite || t.fixed.count > 3 || b > 18 { broken += 1; print("     broken:", h.name, target.name, e, b) }
                if k == 0 { errors.append(e); boosts.append(b); rough.append((e, h.name)); if h.id % 10 == 0 { quietest = min(quietest, t.sessionLevel()) } } } }
        errors.sort(); boosts.sort(); rough.sort { $0.0 > $1.0 }
        func q(_ v: [Double], _ p: Double) -> String { String(format: "%.1f", v[Int(Double(v.count - 1) * p)]) }
        print("     error median \(q(errors, 0.5)) p90 \(q(errors, 0.9)) max \(q(errors, 1)) dB | boost median \(q(boosts, 0.5)) p99 \(q(boosts, 0.99)) max \(q(boosts, 1)) dB | quietest session \(quietest) dB | slowest fit \(Int(slowest * 1000)) ms")
        print("     hardest:", rough.prefix(5).map { "\($0.1) \(String(format: "%.1f", $0.0))" })
        check(broken == 0, "\(count) fits are sane"); check(errors[errors.count / 2] < 1, "typical headphone lands within 1 dB of its target")
        let plain = Tuning(headphone: "Unknown"); check(Session(plain).level.isFinite && plain.filters(plain.centers).allSatisfy { $0.gain == 0 }, "unlisted headphones start flat")
    }
}
