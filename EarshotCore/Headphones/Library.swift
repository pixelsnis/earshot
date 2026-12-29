import Foundation

struct Target: Codable, Equatable { let name: String, note: String, curve: [Double] }

struct Headphone: Identifiable, Equatable {
    let id: Int, name: String, source: String, rig: String
    var byEar = false       // the measurement is too far from any target to start from: bone conduction, for one
}

/// Thousands of measured headphones and the targets that suit each measuring rig. Built from AutoEq by tools/make_data.py; works offline.
final class Library {
    let headphones: [Headphone]
    private let curves: Data, rigs: [String: [Target]], names: OpaquePointer
    private struct Index: Decodable { let models: [[String]] }

    init(_ folder: URL) throws {
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: folder.appendingPathComponent("headphones.json")))
        let byEar = Set(try JSONDecoder().decode([[String]].self, from: Data(contentsOf: folder.appendingPathComponent("by-ear.json"))))
        headphones = index.models.enumerated().map { Headphone(id: $0, name: $1[0], source: $1[1], rig: $1[2], byEar: byEar.contains([$1[0], $1[1]])) }
        curves = try Data(contentsOf: folder.appendingPathComponent("curves.bin"))
        rigs = try JSONDecoder().decode([String: [Target]].self, from: Data(contentsOf: folder.appendingPathComponent("targets.json")))
        guard curves.count == headphones.count * Tuning.freqs.count * 2 else { throw CocoaError(.fileReadCorruptFile) }
        names = names_new(headphones.map { Self.plain($0.name) + "\n" }.joined(), Int32(headphones.count))
    }
    deinit { names_free(names) }

    func stock(_ h: Headphone) -> [Double] {
        let n = Tuning.freqs.count, at = h.id * n * 2
        return (0..<n).map { i in Double(Int16(truncatingIfNeeded: Int(curves[at + 2 * i]) | Int(curves[at + 2 * i + 1]) << 8)) / 100 }
    }
    /// The first one is the default.
    func targets(_ rig: String?) -> [Target] { rig.flatMap { rigs[$0] } ?? [] }

    func tuning(_ h: Headphone) -> Tuning {
        h.byEar ? Tuning(headphone: h.name) : Tuning(headphone: h.name, source: h.source, rig: h.rig, stock: stock(h), target: targets(h.rig)[0])
    }
    /// A starting point for tuning again. Sounds from Earshot 1.0 move to today's filters here, and only here.
    func renewed(_ t: Tuning) -> Tuning {
        if t.version == Tuning.current { return t }
        if headphones.contains(where: { $0.byEar && $0.name == t.headphone && $0.source == t.source }) { return Tuning(headphone: t.headphone) }
        return t.target.flatMap { retarget(t, to: $0) } ?? Tuning(headphone: t.headphone)
    }
    /// The same headphone aimed at another target. Uses the curve saved in the tuning, not the library's current one.
    func retarget(_ t: Tuning, to name: String) -> Tuning? {
        guard let stock = t.stock, let rig = t.rig, let target = targets(rig).first(where: { $0.name == name }) else { return nil }
        return Tuning(headphone: t.headphone, source: t.source, rig: rig, stock: stock, target: target)
    }

    // MARK: Search
    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased() }
    private static func keeps(_ c: Unicode.Scalar) -> Bool { CharacterSet.alphanumerics.contains(c) || c == "+" }
    private static func squash(_ s: String) -> String { String(fold(s).unicodeScalars.filter(keeps)) }
    /// A name as names_new wants it. Nearly all are plain ASCII, which it reads as they are.
    private static func plain(_ name: String) -> String {
        if name.utf8.allSatisfy({ $0 < 0x80 }) { return name }
        return String(String.UnicodeScalarView(fold(name).unicodeScalars.map { keeps($0) ? $0 : " " }))
    }
    /// "6xx", "hd6xx" and "Sennheiser HD 6XX" all find the same headphone.
    func search(_ text: String, limit: Int = 6) -> [Headphone] {
        let words = text.split(whereSeparator: \.isWhitespace).map { Self.squash(String($0)) }.filter { !$0.isEmpty }
        guard !words.isEmpty, limit > 0 else { return [] }
        var best = [Int32](repeating: 0, count: limit)
        let found = names_find(names, words.joined(), words.joined(separator: " "), &best, Int32(limit))
        return best.prefix(Int(found)).map { headphones[Int($0)] }
    }
    /// Bluetooth headphones usually carry their model in the device name: "Sam's AirPods Max".
    func guess(device: String) -> [Headphone] {
        var s = device
        for mark in ["’s ", "'s "] { if let r = s.range(of: mark) { s = String(s[r.upperBound...]) } }
        return Self.squash(s).count < 5 ? [] : search(s, limit: 3)
    }
}
