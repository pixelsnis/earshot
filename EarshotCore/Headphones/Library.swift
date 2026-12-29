import Foundation

struct Target: Codable, Equatable { let name: String, note: String, curve: [Double] }

struct Headphone: Identifiable, Equatable {
    let id: Int, name: String, source: String, rig: String
    fileprivate let key: String
}

/// Thousands of measured headphones and the targets that suit each measuring rig. Built from AutoEq by tools/make_data.py; works offline.
final class Library {
    let headphones: [Headphone]
    private let curves: Data, rigs: [String: [Target]]
    private struct Index: Decodable { let models: [[String]] }

    init(_ folder: URL) throws {
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: folder.appendingPathComponent("headphones.json")))
        headphones = index.models.enumerated().map { Headphone(id: $0, name: $1[0], source: $1[1], rig: $1[2], key: Self.squash($1[0])) }
        curves = try Data(contentsOf: folder.appendingPathComponent("curves.bin"))
        rigs = try JSONDecoder().decode([String: [Target]].self, from: Data(contentsOf: folder.appendingPathComponent("targets.json")))
        guard curves.count == headphones.count * Tuning.freqs.count * 2 else { throw CocoaError(.fileReadCorruptFile) }
    }

    func stock(_ h: Headphone) -> [Double] {
        let n = Tuning.freqs.count, at = h.id * n * 2
        return (0..<n).map { i in Double(Int16(truncatingIfNeeded: Int(curves[at + 2 * i]) | Int(curves[at + 2 * i + 1]) << 8)) / 100 }
    }
    /// The first one is the default.
    func targets(_ rig: String?) -> [Target] { rig.flatMap { rigs[$0] } ?? [] }

    func tuning(_ h: Headphone) -> Tuning {
        Tuning(headphone: h.name, source: h.source, rig: h.rig, stock: stock(h), target: targets(h.rig)[0])
    }
    /// The same headphone aimed at another target. Uses the curve saved in the tuning, not the library's current one.
    func retarget(_ t: Tuning, to name: String) -> Tuning? {
        guard let stock = t.stock, let rig = t.rig, let target = targets(rig).first(where: { $0.name == name }) else { return nil }
        return Tuning(headphone: t.headphone, source: t.source, rig: rig, stock: stock, target: target)
    }

    // MARK: Search
    private static func squash(_ s: String) -> String {
        String(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "+" })
    }
    /// "6xx", "hd6xx" and "Sennheiser HD 6XX" all find the same headphone.
    func search(_ text: String, limit: Int = 6) -> [Headphone] {
        let whole = Self.squash(text), words = text.split(whereSeparator: \.isWhitespace).map { Self.squash(String($0)) }.filter { !$0.isEmpty }
        guard !whole.isEmpty else { return [] }
        let hits = headphones.compactMap { h -> (Int, Headphone)? in
            if h.key == whole { return (0, h) }
            if h.key.contains(whole) {      // "hd 600" is the HD 600 before it is the AH-D600
                let parts = h.name.split { !$0.isLetter && !$0.isNumber }.map { Self.squash(String($0)) }
                let tails = parts.indices.map { parts[$0...].joined() }
                return (tails.contains(whole) ? 1 : tails.contains { $0.hasPrefix(whole) } ? 2 : 3, h)
            }
            return words.allSatisfy(h.key.contains) ? (4, h) : nil
        }
        return hits.sorted { ($0.0, $0.1.name.count, $0.1.id) < ($1.0, $1.1.name.count, $1.1.id) }.prefix(limit).map(\.1)
    }
    /// Bluetooth headphones usually carry their model in the device name: "Sam's AirPods Max".
    func guess(device: String) -> [Headphone] {
        var s = device
        for mark in ["’s ", "'s "] { if let r = s.range(of: mark) { s = String(s[r.upperBound...]) } }
        return Self.squash(s).count < 5 ? [] : search(s, limit: 3)
    }
}
