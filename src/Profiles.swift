import Foundation

struct Profile: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String, tuning: Tuning, gains: [Double]
    var picks: [Double]                 // what the listening test found, untouched by later edits
}

/// What is saved: every profile, and which one each output uses.
struct Shelf: Codable, Equatable {
    var profiles: [Profile] = [], assigned: [String: UUID] = [:]      // output UID: profile
    func profile(on uid: String?) -> Profile? { uid.flatMap { assigned[$0] }.flatMap { id in profiles.first { $0.id == id } } }

    /// Version 1 knew one headphone and one output. These numbers reproduce its sound exactly.
    static func migrate(_ old: Data, _ library: Library) -> Shelf? {
        struct Old: Decodable { let gains: [Double], deviceUID: String, picks: [Double]? }
        guard let o = try? JSONDecoder().decode(Old.self, from: old), o.gains.count == 4, let h = library.headphones.first(where: { $0.name == "Sennheiser HD 6XX" }) else { return nil }
        var t = library.tuning(h)
        t.centers = [5.5, -2.5, -1.5, 3.0]
        t.fixed = [Filter(kind: .peak, freq: 1216, gain: -1.5, q: 2.1), Filter(kind: .peak, freq: 2160, gain: 1.6, q: 2.5)]
        let p = Profile(name: h.name, tuning: t, gains: o.gains, picks: o.picks?.count == 4 ? o.picks! : o.gains)
        return Shelf(profiles: [p], assigned: [o.deviceUID: p.id])
    }
}
