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
                for f in [20.0, 30, 60, 95, 200, 500, 1216, 2160, 3000, 8500, 12000] {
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

    /// Every pick path through each part: in range, equally loud sides, no clipping, and progress that always moves and ends full.
    func testEveryPickPath() {
        var paths = 0, bad = 0, stuck = 0, longest = 0, worstMatch = 0.0, worstPeak = -99.0
        for part in 0..<4 {
            var start = Session(hd); while start.axis < part { start.pick(nil) }
            func walk(_ s: Session) {
                if s.finished || s.axis != part { paths += 1; longest = max(longest, s.index - start.index); if abs(s.fill[part] - 1) > 1e-9 { stuck += 1 }; return }
                for side in 0...1 { let o = s.option(side)
                    if !hd.range(part).contains(o[part]) && abs(o[part] - hd.centers[part]) > Axis.all[part].reach + 1e-9 { bad += 1 }
                    worstPeak = max(worstPeak, hd.peak(o) + s.trim(side)) }
                worstMatch = max(worstMatch, abs(hd.loudness(s.option(0)) + s.trim(0) - hd.loudness(s.option(1)) - s.trim(1)))
                for c in [0, 1, nil] as [Int?] { var n = s; n.pick(c); if n.fill[part] <= s.fill[part] { stuck += 1 }; walk(n) }
            }
            walk(start)
        }
        check(bad == 0, "\(paths) pick paths stay in range"); check(stuck == 0, "progress always moves, and ends full"); check(longest <= 8, "no part takes more than 8 picks (\(longest))")
        check(worstMatch < 0.01, "options loudness matched (model)"); check(worstPeak <= 0.05, "headroom: peak gain \(String(format: "%.2f", worstPeak)) dB")
    }

    /// Staying on the target is easy, and leaving it takes more than one lucky guess.
    func testLeavingTheTargetTakesTwoWins() {
        func change(_ s: Session) -> Int { s.option(0) == s.values ? 1 : 0 }        // the side with the change
        for _ in 0..<20 {
            var stay = Session(hd); while !stay.finished { stay.pick(1 - change(stay)) }
            check(stay.values == hd.centers && stay.index == 8, "keeping the sound so far ends on the target after 8 picks")
            var either = Session(hd); while !either.finished { either.pick(nil) }
            check(either.values == hd.centers && either.index == 8, "so does Either")

            var s = Session(hd); let first = change(s), tried = s.option(first)
            s.pick(first)
            check(s.values == hd.centers && change(s) == 1 - first && s.option(1 - first) == tried, "one win asks again with the sides swapped")
            var lucky = s; lucky.pick(1 - change(lucky)); check(lucky.axis == 0 && lucky.option(change(lucky)) == tried, "a split asks a third time")
            var won = lucky; won.pick(change(won)); check(won.values == tried, "two of three moves")
            lucky.pick(1 - change(lucky)); check(lucky.values == hd.centers && lucky.option(change(lucky)) != tried, "one of three does not, and the other direction is next")
            s.pick(change(s)); check(s.values == tried, "two wins move")
            s.undo(); check(s.values == hd.centers && s.index == 1, "undo"); s.undo(); check(s.index == 0 && !s.canUndo, "undo to the start")

            var bass = Session(hd); while bass.axis == 0 { let c = change(bass); bass.pick(bass.option(c)[0] > bass.values[0] ? c : 1 - c) }
            check(abs(bass.values[0] - hd.centers[0] - 6) < 1e-9, "always wanting more bass reaches 6 dB")
        }
    }

    /// Finishing doesn't change the volume, and the target and the original play as loud as your own sound.
    func testComparisonsAreEquallyLoud() {
        for h in library.headphones where h.id % 200 == 0 && !h.byEar {
            let t = library.tuning(h), song = Tuning.grid.map { 1 / (1 + pow($0 / 150, 2)) }
            var s = Session(t, song: song), last = 0.0
            while !s.finished { let c = s.option(0) == s.values ? 1 : 0, side = s.index % 5 < 3 ? c : 1 - c, kept = [s.option(0), s.option(1)], trims = [s.trim(0), s.trim(1)]
                s.pick(side, song: song); if let i = kept.firstIndex(of: s.values) { last = trims[i] } }
            var p = Profile(name: "", picked: Sound(tuning: t, gains: s.values), level: s.finalLevel)
            check(abs(p.trim() - last) < 1e-6, "\(h.name): no jump after the last pick (\(p.trim() - last) dB)")
            p.aim(at: t); p.onTarget = false; let own = p.trim()
            defer { p.aim(at: t); p.onTarget = false; check(p.trim() == own, "\(h.name): trying other targets leaves your own volume alone") }
            for target in library.targets(h.rig) {
                p.aim(at: library.retarget(t, to: target.name)!)
                let aimed = p.trim() + t.loudness(of: p.aimed.filters); p.onTarget = false
                let mine = p.trim() + t.loudness(of: p.mine.filters), original = p.trim(original: true)
                check(abs(aimed - mine) < 0.01 && abs(original - mine) < 0.01, "\(h.name), \(target.name): equally loud (\(aimed), \(mine), \(original))")
                check(p.trim() + p.mine.peak < 0.01 && original < 0.01, "and without clipping")
            }
        }
    }

    /// Loudness match holds on real noise, measured independently through the DSP: music-like, and with heavy bass that only the live match knows about.
    func testOptionsAreEquallyLoudOnRealSignals() {
        var pink = [Float](), bq = [Double](repeating: 0, count: 7), srand = SystemRandomNumberGenerator()
        for _ in 0..<(N * 8) { let w = Double.random(in: -1...1, using: &srand)
            bq[0] = 0.99886 * bq[0] + w * 0.0555179; bq[1] = 0.99332 * bq[1] + w * 0.0750759; bq[2] = 0.969 * bq[2] + w * 0.153852
            bq[3] = 0.8665 * bq[3] + w * 0.3104856; bq[4] = 0.55 * bq[4] + w * 0.5329522; bq[5] = -0.7616 * bq[5] - w * 0.016898
            pink.append(Float((bq[0...5].reduce(0, +) + bq[6] + w * 0.5362) * 0.03)); bq[6] = w * 0.115926 }
        var plain = hd; plain.stock = nil                   // the meter below hears the EQ, not the headphone
        let boost = [Filter(kind: .lowShelf, freq: 100, gain: 10, q: 0.7)], heavy = Filter.response(boost, at: Tuning.grid).map { pow(10, $0 / 10) }
        let e = eng_new()!; var b = Tuning.params(boost, trim: -10, fs: 48000); eng_set(e, &b); let bassy = render(e, pink)
        func widest(_ x: [Float], _ song: [Double]?) -> Double {
            (0..<4).map { i in var lo = hd.centers, hi = lo; lo[i] -= Axis.all[i].step; hi[i] += Axis.all[i].step
                let l = [lo, hi].map { g -> Double in let e = eng_new()!; var p = Tuning.params(hd.filters(g), trim: -10 - plain.loudness(g, song: song), fs: 48000); eng_set(e, &p); return kpower(Array(render(e, x)[4800...])) }
                return abs(l[1] - l[0]) }.max()!
        }
        let usual = widest(pink, nil), blind = widest(bassy, nil), live = widest(bassy, heavy)
        print(String(format: "     widest pair: pink %.2f dB, heavy bass %.2f dB, heavy bass with the live match %.2f dB", usual, blind, live))
        check(usual < 1, "pairs match on pink noise"); check(live < 0.4 && live < blind, "the live match is closer on heavy bass")
        let flat = Tuning.song((0..<2048).map { $0 == 0 ? 0 : 1 / Double($0) }, hz: 48000 / 4096), mid = flat[60]
        check(zip(Tuning.grid, flat).allSatisfy { $0 < 40 || abs(10 * log10($1 / mid)) < 0.7 }, "pink noise comes out even in the song spectrum")
    }

    /// What other apps get: filters they can read, and the same sound.
    func testExport() {
        let g = [hd.centers[0] + 2, hd.centers[1], hd.centers[2], 1.5], text = hd.parametricText(g)
        check(text.contains("ON HSC Fc 7000 Hz Gain 1.5 dB") && text.contains("ON LSC Fc 95 Hz") && !text.contains("Fc 12 Hz"), "parametric EQ text\n\(text)")
        let bands = (try! JSONSerialization.jsonObject(with: hd.eqMacPreset(g, name: "")) as! [[String: Any]])[0]["bands"] as! [[String: Any]]
        check(bands.count == hd.filters(g).count - 1 && bands.allSatisfy { $0["frequency"] as! Double >= 20 } && bands[3]["type"] as! Int == 10, "eqMac preset")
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
        // Earshot 1.0 saved neither a version nor a level
        var json = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Profile(name: "1.0", picked: Sound(tuning: hd, gains: [5, -2, 0, 4]), level: -9))) as! [String: Any]
        json["level"] = nil
        for k in ["picked", "mine"] { var s = json[k] as! [String: Any], t = s["tuning"] as! [String: Any]; t["version"] = nil; s["tuning"] = t; json[k] = s }
        var target = json["target"] as! [String: Any]; target["version"] = nil; json["target"] = target
        let v1 = try! JSONDecoder().decode(Profile.self, from: JSONSerialization.data(withJSONObject: json))
        check(v1.mine.filters[3] == Filter(kind: .peak, freq: 8500, gain: 4, q: 1.1) && v1.trim() == -v1.mine.peak && v1.mine.tuning.range(0) == (hd.centers[0] - 3.5)...(hd.centers[0] + 3.5), "a 1.0 profile keeps its filters, volume and sliders")
        check(library.renewed(v1.target) == hd, "tuning it again uses today's filters")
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
        var count = 0, broken = 0, errors: [Double] = [], boosts: [Double] = [], quietest = 0.0, slowest = 0.0, rough: [(Double, String)] = [], byEar: [String] = []
        for h in library.headphones { let targets = library.targets(h.rig); if targets.isEmpty { broken += 1 }
            let stock = library.stock(h)
            for (k, target) in targets.enumerated() { if k > 0 && h.id % 5 != 0 { continue }
                let t0 = Date(), t = Tuning(headphone: h.name, source: h.source, rig: h.rig, stock: stock, target: target); slowest = max(slowest, Date().timeIntervalSince(t0)); count += 1
                let y = t.heard(t.filters(t.centers)), d = zip(zip(Tuning.freqs, y), target.curve).filter { (50...6500).contains($0.0.0) }.map { $0.0.1 - $0.1 }
                let mean = d.reduce(0, +) / Double(d.count), e = sqrt(d.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(d.count)), b = t.peak(t.centers)
                if !e.isFinite || !b.isFinite || t.fixed.count > 5 || b > 18 { broken += 1; print("     broken:", h.name, target.name, e, b) }
                if k == 0 { errors.append(e); boosts.append(b); rough.append((e, h.name)); if e > 5 { byEar.append(h.name + h.source) }; if h.id % 10 == 0 { quietest = min(quietest, t.sessionLevel()) } } } }
        errors.sort(); boosts.sort(); rough.sort { $0.0 > $1.0 }
        func q(_ v: [Double], _ p: Double) -> String { String(format: "%.1f", v[Int(Double(v.count - 1) * p)]) }
        print("     error median \(q(errors, 0.5)) p90 \(q(errors, 0.9)) max \(q(errors, 1)) dB | boost median \(q(boosts, 0.5)) p99 \(q(boosts, 0.99)) max \(q(boosts, 1)) dB | quietest session \(quietest) dB | slowest fit \(Int(slowest * 1000)) ms")
        print("     hardest:", rough.prefix(5).map { "\($0.1) \(String(format: "%.1f", $0.0))" })
        check(broken == 0, "\(count) fits are sane"); check(errors[errors.count / 2] < 1, "typical headphone lands within 1 dB of its target")
        check(byEar == library.headphones.filter(\.byEar).map { $0.name + $0.source }, "by-ear.json lists the \(byEar.count) headphones that end up more than 5 dB off: \(byEar)")
        check(library.tuning(find("Shokz OpenRun")).target == nil && hd.target == "Harman", "those start from flat")
        let plain = Tuning(headphone: "Unknown"); check(plain.sessionLevel().isFinite && plain.filters(plain.centers).allSatisfy { $0.gain == 0 }, "unlisted headphones start flat")
    }
}
