import AppKit
import Accelerate
import SwiftUI

/// App state: which screen is showing, which sound is playing, and what is saved.
final class Tuner: ObservableObject {
    enum Screen { case home, search, ready, pick }
    enum Hint { case middle, left, right }
    @Published private(set) var screen = Screen.home
    @Published private(set) var shelf = Shelf()
    @Published private(set) var draft: Tuning?      // the headphone being set up
    @Published private(set) var session: Session?
    @Published private(set) var side = 0            // which option is playing
    @Published private(set) var hovering: Int?
    @Published private(set) var hint: Hint?         // where the demonstration cursor is
    @Published private(set) var original = false    // comparing against the untouched headphones
    @Published private(set) var edits: [Profile] = []   // earlier settings, for undo
    @Published var renaming = false
    @Published var query = "" { didSet { if query != oldValue { results = query.isEmpty ? guesses : library.search(query); choice = 0 } } }
    @Published private(set) var results: [Headphone] = []
    @Published var choice = 0
    @Published var paused = false { didSet { apply() } }
    @Published var visible = false { didSet { if !visible { original = false; renaming = false; endHint() }; visible ? scheduleFlip() : flip?.invalidate(); meter.run(visible); apply() } }

    let engine: AudioEngine, library: Library, meter: Meter
    var close: () -> Void = {}
    private var retuning: UUID?                     // set while tuning an existing profile again
    private var output: OutputDevice?, draftLevel = 0.0
    private var flip: Timer?, lastPick = Date.distantPast
    private var hinting: [Timer] = [], rest: NSPoint?
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    private let store: UserDefaults?
    static let listen: TimeInterval = 3
    var pickGap: TimeInterval = 0.35

    init(engine: AudioEngine, library: Library, store: UserDefaults?) {
        self.engine = engine; self.library = library; self.store = store; meter = Meter(engine)
        if let d = store?.data(forKey: "shelf"), let s = try? JSONDecoder().decode(Shelf.self, from: d) { shelf = s }
        else if let d = store?.data(forKey: "profile"), let s = Shelf.migrate(d, library) { shelf = s; save() }
        engine.wanted = { [weak self] in self?.wants($0) ?? false }
        engine.onSampleRate = { [weak self] in self?.apply() }
        engine.onDevice = { [weak self] in self?.edits = []; self?.original = false; self?.renaming = false; self?.apply() }
        apply()
    }

    /// The profile for the output in use.
    var profile: Profile? { shelf.profile(on: engine.device?.uid) }
    private var listening: Bool { visible && (screen == .ready || screen == .pick) }
    private func wants(_ d: OutputDevice) -> Bool {
        if listening { return !d.isSpeaker }
        return !paused && shelf.profile(on: d.uid) != nil
    }
    var axis: Axis { Axis.all[session?.round.axis ?? 0] }
    private var guesses: [Headphone] { engine.device.map { library.guess(device: $0.name) } ?? [] }

    // MARK: Setup
    func find() { retuning = nil; draft = nil; query = ""; results = guesses; choice = 0; original = false; screen = .search; apply() }
    func choose(_ h: Headphone) { prepare(library.tuning(h)) }
    func chooseUnlisted() { prepare(Tuning(headphone: query.trimmingCharacters(in: .whitespaces).isEmpty ? "My headphones" : query.trimmingCharacters(in: .whitespaces))) }
    func tuneAgain() { if let p = profile { original = false; prepare(p.target); retuning = p.id } }
    private func prepare(_ t: Tuning) { draft = t; draftLevel = t.sessionLevel(); screen = .ready; apply() }
    func aim(_ target: String) { if let t = draft.flatMap({ library.retarget($0, to: target) }) { draft = t; draftLevel = t.sessionLevel(); apply() } }
    /// The ready screen's one button: Play until there is music, then Start.
    func go() {
        guard screen == .ready, let d = engine.device, !d.isSpeaker else { return }
        if engine.hearing { start() } else if !engine.hearsNothing { engine.play() }
    }
    func start() {
        guard screen == .ready, engine.phase == .live, let t = draft else { return }
        output = engine.device; lastPick = Date()
        session = Session(t); side = 0; hovering = nil; screen = .pick
        rest = pointer(); showHint(); apply()
    }
    func cancel() { endHint(); flip?.invalidate(); draft = nil; session = nil; retuning = nil; screen = .home; apply() }
    func back() {
        switch screen {
        case .pick: if session?.canUndo == true { undo() } else { endHint(); flip?.invalidate(); session = nil; screen = .ready; apply() }
        case .ready: if retuning != nil { cancel() } else { screen = .search; apply() }
        case .search: cancel()
        case .home: break
        }
    }

    // MARK: Picks
    func pick(_ s: Int?) {
        guard screen == .pick, engine.phase == .live, Date().timeIntervalSince(lastPick) > pickGap else { return }  // ignore double clicks
        lastPick = Date(); endHint(); rest = nil
        session!.pick(s); side = 0; hovering = nil
        if session!.finished { finish() } else { scheduleFlip(); apply() }
    }
    func undo() { if screen == .pick, session?.canUndo == true { session!.undo(); side = 0; scheduleFlip(); apply() } }
    private func finish() {
        flip?.invalidate()
        guard let s = session, let d = output else { return }
        if let i = shelf.profiles.firstIndex(where: { $0.id == retuning }) {
            let name = shelf.profiles[i].name
            shelf.profiles[i] = Profile(name: name, picked: Sound(tuning: s.tuning, gains: s.values)); shelf.profiles[i].id = retuning!
            shelf.assigned[d.uid] = shelf.profiles[i].id
        } else {
            let p = Profile(name: unused(s.tuning.headphone), picked: Sound(tuning: s.tuning, gains: s.values))
            shelf.profiles.append(p); shelf.assigned[d.uid] = p.id
        }
        edits = []; paused = false; save(); cancel()
    }
    private func unused(_ name: String) -> String {
        let taken = Set(shelf.profiles.map(\.name))
        return taken.contains(name) ? (2...).lazy.map { "\(name) \($0)" }.first { !taken.contains($0) }! : name
    }

    // MARK: Profiles
    /// Use this profile on the current output from now on. nil = leave this output alone.
    func assign(_ id: UUID?) {
        guard let d = engine.device else { return }
        if id != nil { paused = false }     // choosing a sound means wanting to hear it
        shelf.assigned[d.uid] = id; edits = []; original = false; renaming = false; save(); apply()
    }
    func rename(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { change { $0.name = n }; save() }
        renaming = false
    }
    func remove() {
        guard let id = profile?.id else { return }
        shelf.profiles.removeAll { $0.id == id }; shelf.assigned = shelf.assigned.filter { $0.value != id }
        edits = []; original = false; save(); apply()
    }

    // MARK: Listening
    private func scheduleFlip() {
        flip?.invalidate()
        guard screen == .pick, hovering == nil, hint == nil, visible else { return }
        let t = Timer(timeInterval: Self.listen, repeats: true) { [weak self] _ in self?.play(1 - (self?.side ?? 0)) }
        RunLoop.main.add(t, forMode: .common); flip = t
    }
    func flipNow() { endHint(); play(1 - side); scheduleFlip() }
    /// Called for every movement over a side.
    func hover(_ s: Int, _ inside: Bool) {
        if inside {
            // Start sits where the left side appears, so a mouse that has not moved since is not choosing anything.
            if let r = rest, hypot(pointer().x - r.x, pointer().y - r.y) < 4 { return }
            rest = nil
            guard hovering != s else { return }
            endHint(); hovering = s; play(s)
        } else if hovering == s { hovering = nil } else { return }
        scheduleFlip()
    }
    /// A cursor shows the first pick's gesture: rest on the left, cross to the right, come back. Doing anything yourself ends it.
    private func showHint() {
        endHint(); flip?.invalidate()
        func at(_ s: TimeInterval, _ f: @escaping (Tuner) -> Void) {
            let t = Timer(timeInterval: s, repeats: false) { [weak self] _ in if let self { f(self) } }
            RunLoop.main.add(t, forMode: .common); hinting.append(t)
        }
        let cross = 0.2     // into the glide, when the cursor reaches the other side
        at(0.3) { $0.hint = .middle }
        at(0.5) { $0.hint = .left }
        at(1.5) { $0.hint = .right }; at(1.5 + cross) { $0.play(1) }
        at(2.7) { $0.hint = .left }; at(2.7 + cross) { $0.play(0) }
        at(3.7) { $0.endHint(); $0.scheduleFlip() }
    }
    private func endHint() { hinting.forEach { $0.invalidate() }; hinting = []; if hint != nil { hint = nil } }
    private func play(_ s: Int) { if side != s { side = s; apply() } }

    // MARK: Editing
    private func change(_ f: (inout Profile) -> Void) {
        guard let id = profile?.id, let i = shelf.profiles.firstIndex(where: { $0.id == id }) else { return }
        f(&shelf.profiles[i])
    }
    func setOriginal(_ on: Bool) { if original != on, !on || (screen == .home && profile != nil) { original = on; apply() } }
    /// Call before a change so it can be undone.
    func beginEdit() { if let p = profile, edits.last != p { edits.append(p) } }
    func undoEdit() {
        guard let old = edits.popLast() else { return }
        change { let name = $0.name; $0 = old; $0.name = name }; save(); apply()
    }
    func adjust(_ i: Int, to v: Double) {
        change {
            if $0.onTarget { $0.mine = $0.aimed; $0.onTarget = false }      // moving a slider makes it yours, starting from what is playing
            let r = $0.mine.tuning.range(i); $0.mine.gains[i] = min(max(v, r.lowerBound), r.upperBound)
        }
        apply()
    }

    // MARK: My picks or the target
    /// Pressing your own side again drops the slider changes.
    func hearMine() {
        guard let p = profile else { return }
        if p.onTarget { change { $0.onTarget = false } } else if p.edited { beginEdit(); change { $0.mine = $0.picked } } else { return }
        save(); apply()
    }
    /// Play the target. A name picks another one first; choosing always means hearing.
    func hearTarget(_ name: String? = nil) {
        guard let p = profile else { return }
        var t = p.target
        if let name, name != t.target {
            if name == p.picked.tuning.target { t = p.picked.tuning } else if let new = library.retarget(p.picked.tuning, to: name) { t = new } else { return }
        }
        change { $0.target = t; $0.onTarget = true }; save(); apply()
    }
    func save() { if let d = try? JSONEncoder().encode(shelf) { store?.set(d, forKey: "shelf") } }

    private func apply() {
        var filters: [Filter] = [], trim = 0.0
        if listening, screen == .pick, let s = session {
            let g = s.option(side); filters = s.tuning.filters(g); trim = s.trim(g)
        } else if listening {
            trim = draftLevel
        } else if let p = profile {
            // Only as much headroom as this sound needs. The target and "original" are kept from playing louder than yours, so the comparison is fair.
            let s = p.playing, mine = p.mine.loudness - p.mine.peak
            trim = original ? min(0, s.loudness - s.peak) : -s.peak
            if p.onTarget { trim = min(trim, original ? mine : mine - s.loudness) }
            if !original { filters = s.filters }
        }
        var e = Tuning.params(filters, trim: trim, fs: engine.sampleRate)
        eng_set(engine.dsp, &e)
    }

    // MARK: Export
    func export(to folder: URL? = nil) {
        guard let p = profile else { return }
        let dir = folder ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("Earshot")
        let name = String(p.name.map { "/:".contains($0) ? "-" : $0 })
        let txt = dir.appendingPathComponent("\(name) parametric EQ.txt"), json = dir.appendingPathComponent("\(name) for eqMac.json")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try p.playing.tuning.parametricText(p.playing.gains).write(to: txt, atomically: true, encoding: .utf8)
            try p.playing.tuning.eqMacPreset(p.playing.gains, name: p.name).write(to: json)
            if folder == nil { NSWorkspace.shared.activateFileViewerSelecting([txt, json]) }
        } catch { NSAlert(error: error).runModal() }
    }

    // MARK: Keys
    /// typing: a text field has the keyboard, so letters, space and delete belong to it.
    func key(_ e: NSEvent, typing: Bool) -> Bool {
        let down = e.type == .keyDown
        if screen == .search {
            switch e.keyCode {
            case 125: if down { choice = min(choice + 1, max(0, results.count - 1)) }
            case 126: if down { choice = max(choice - 1, 0) }
            case 36, 76: if down, results.indices.contains(choice) { choose(results[choice]) }
            case 53: if down { back() }
            default: return false
            }
            return true
        }
        if typing { return false }
        switch (screen, e.keyCode) {
        case (.home, 49) where profile != nil: if !e.isARepeat { setOriginal(down) }
        case (.home, 51) where profile != nil: if down { undoEdit() }
        case (_, 53): if down { close() }
        case (.ready, 36), (.ready, 49), (.ready, 76): if down, !e.isARepeat { go() }
        case (.ready, 51): if down { back() }
        case (.pick, 123): if down, !e.isARepeat { pick(0) }
        case (.pick, 124): if down, !e.isARepeat { pick(1) }
        case (.pick, 125): if down, !e.isARepeat { pick(nil) }
        case (.pick, 49): if down, !e.isARepeat { flipNow() }
        case (.pick, 51): if down, !e.isARepeat { back() }
        default: return false
        }
        return true
    }
}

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
