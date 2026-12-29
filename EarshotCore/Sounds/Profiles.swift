import Foundation

/// One complete EQ.
struct Sound: Codable, Equatable {
    var tuning: Tuning, gains: [Double]
    var filters: [Filter] { tuning.filters(gains) }
    var peak: Double { tuning.peak(gains) }
    var preamp: Double { tuning.preamp(gains) }
    func matches(_ o: Sound) -> Bool { tuning == o.tuning && zip(gains, o.gains).allSatisfy { abs($0 - $1) < 0.01 } }
}

/// The listener's own sound and a target to compare it with. Choosing another target never touches the listener's sound.
struct Profile: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var picked: Sound                   // what the listening test found, untouched by later edits
    var mine: Sound                     // the same, plus any slider changes
    var target: Tuning                  // its centres are the target's own sound
    var onTarget = false                // which of the two is playing
    var level: Double?                  // how loud it plays. nil: as loud as fits, as in Earshot 1.0
    var room: Double?                   // the loudest the chosen target can play, if that has to hold your own sound back too

    var aimed: Sound { Sound(tuning: target, gains: target.centers) }
    var playing: Sound { onTarget ? aimed : mine }
    var edited: Bool { !mine.matches(picked) }

    init(name: String, picked: Sound, level: Double? = nil) { self.name = name; self.picked = picked; self.level = level; mine = picked; target = picked.tuning }

    /// All sounds of a profile are weighed on the same headphone and song, so they can be compared.
    private func loudness(_ s: Sound, _ song: [Double]? = nil) -> Double { picked.tuning.loudness(of: s.filters, song: song) }
    /// The gain to play at. The target and the original follow the loudness of your own sound, so the comparison is fair.
    func trim(original: Bool = false, song: [Double]? = nil) -> Double {
        var t = min(level.map { min($0, room ?? $0) - loudness(mine) } ?? 0, -mine.peak)
        if onTarget { t = min(t + loudness(mine, song) - loudness(aimed, song), -aimed.peak) }
        return original ? min(0, t + loudness(playing, song)) : t
    }
    /// Plays this target, and makes sure your own sound is no louder than it can go. The next target starts afresh.
    mutating func aim(at t: Tuning) { target = t; onTarget = true; room = loudness(aimed) - aimed.peak }

    private enum Keys: String, CodingKey { case id, name, picked, mine, target, onTarget, level, room, tuning, gains, picks }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Keys.self)
        id = try c.decode(UUID.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        if let s = try c.decodeIfPresent(Sound.self, forKey: .picked) {
            picked = s; mine = try c.decode(Sound.self, forKey: .mine); target = try c.decode(Tuning.self, forKey: .target); onTarget = try c.decode(Bool.self, forKey: .onTarget)
            level = try c.decodeIfPresent(Double.self, forKey: .level); room = try c.decodeIfPresent(Double.self, forKey: .room)
        } else {                        // version 2.0 kept one tuning for everything
            target = try c.decode(Tuning.self, forKey: .tuning)
            picked = Sound(tuning: target, gains: try c.decode([Double].self, forKey: .picks)); mine = Sound(tuning: target, gains: try c.decode([Double].self, forKey: .gains))
        }
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name); try c.encode(picked, forKey: .picked); try c.encode(mine, forKey: .mine)
        try c.encode(target, forKey: .target); try c.encode(onTarget, forKey: .onTarget); try c.encodeIfPresent(level, forKey: .level); try c.encodeIfPresent(room, forKey: .room)
    }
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
        t.version = nil; t.centers = [5.5, -2.5, -1.5, 3.0]
        t.fixed = [Filter(kind: .peak, freq: 1216, gain: -1.5, q: 2.1), Filter(kind: .peak, freq: 2160, gain: 1.6, q: 2.5)]
        var p = Profile(name: h.name, picked: Sound(tuning: t, gains: o.picks?.count == 4 ? o.picks! : o.gains))
        p.mine.gains = o.gains
        return Shelf(profiles: [p], assigned: [o.deviceUID: p.id])
    }
}
