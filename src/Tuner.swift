import AppKit
import Accelerate
import SwiftUI

/// App state: which screen is showing, which sound is playing, and what is saved.
final class Tuner: ObservableObject {
    enum Screen { case home, search, ready, pick }
    @Published private(set) var screen = Screen.home
    @Published private(set) var shelf = Shelf()
    @Published private(set) var draft: Tuning?      // the headphone being set up
    @Published private(set) var session: Session?
    @Published private(set) var side = 0            // which option is playing
    @Published private(set) var hovering: Int?
    @Published private(set) var original = false    // comparing against the untouched headphones
    @Published private(set) var edits: [Profile] = []   // earlier settings, for undo
    @Published var renaming = false
    @Published var query = "" { didSet { if query != oldValue { results = query.isEmpty ? guesses : library.search(query); choice = 0 } } }
    @Published private(set) var results: [Headphone] = []
    @Published var choice = 0
    @Published var paused = false { didSet { apply() } }
    @Published var visible = false { didSet { if !visible { original = false; renaming = false }; visible ? scheduleFlip() : flip?.invalidate(); meter.run(visible); apply() } }

    let engine: AudioEngine, library: Library, meter: Meter
    var close: () -> Void = {}
    private var retuning: UUID?                     // set while tuning an existing profile again
    private var output: OutputDevice?, draftLevel = 0.0
    private var flip: Timer?, lastPick = Date.distantPast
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
    func tuneAgain() { if let p = profile { original = false; prepare(p.tuning); retuning = p.id } }
    private func prepare(_ t: Tuning) { draft = t; draftLevel = t.sessionLevel(); screen = .ready; apply() }
    func aim(_ target: String) { if let t = draft.flatMap({ library.retarget($0, to: target) }) { draft = t; draftLevel = t.sessionLevel(); apply() } }
    func start() {
        guard screen == .ready, engine.phase == .live, let t = draft else { return }
        output = engine.device; lastPick = Date()
        session = Session(t); side = 0; hovering = nil; screen = .pick
        scheduleFlip(); apply()
    }
    func cancel() { flip?.invalidate(); draft = nil; session = nil; retuning = nil; screen = .home; apply() }
    func back() {
        switch screen {
        case .pick: if session?.canUndo == true { undo() } else { flip?.invalidate(); session = nil; screen = .ready; apply() }
        case .ready: if retuning != nil { cancel() } else { screen = .search; apply() }
        case .search: cancel()
        case .home: break
        }
    }

    // MARK: Picks
    func pick(_ s: Int?) {
        guard screen == .pick, engine.phase == .live, Date().timeIntervalSince(lastPick) > pickGap else { return }  // ignore double clicks
        lastPick = Date()
        session!.pick(s); side = 0; hovering = nil
        if session!.finished { finish() } else { scheduleFlip(); apply() }
    }
    func undo() { if screen == .pick, session?.canUndo == true { session!.undo(); side = 0; scheduleFlip(); apply() } }
    private func finish() {
        flip?.invalidate()
        guard let s = session, let d = output else { return }
        if let i = shelf.profiles.firstIndex(where: { $0.id == retuning }) {
            shelf.profiles[i].tuning = s.tuning; shelf.profiles[i].gains = s.values; shelf.profiles[i].picks = s.values
            shelf.assigned[d.uid] = shelf.profiles[i].id
        } else {
            let p = Profile(name: unused(s.tuning.headphone), tuning: s.tuning, gains: s.values, picks: s.values)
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
        guard screen == .pick, hovering == nil, visible else { return }
        let t = Timer(timeInterval: Self.listen, repeats: true) { [weak self] _ in self?.play(1 - (self?.side ?? 0)) }
        RunLoop.main.add(t, forMode: .common); flip = t
    }
    func flipNow() { play(1 - side); scheduleFlip() }
    func hover(_ s: Int, _ inside: Bool) {
        if inside { hovering = s; play(s) } else if hovering == s { hovering = nil }
        scheduleFlip()
    }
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
    func use(_ gains: [Double]) {
        guard profile != nil, !isUsing(gains) else { return }
        beginEdit(); change { $0.gains = gains }; save(); apply()
    }
    func isUsing(_ gains: [Double]) -> Bool { zip(profile?.gains ?? [], gains).allSatisfy { abs($0 - $1) < 0.01 } }
    func adjust(_ i: Int, to v: Double) {
        guard let r = profile?.tuning.range(i) else { return }
        change { $0.gains[i] = min(max(v, r.lowerBound), r.upperBound) }; apply()
    }
    /// Aim the profile at another target, keeping how far the listener moved away from the old one.
    func retarget(_ name: String) {
        guard let p = profile, p.tuning.target != name, let t = library.retarget(p.tuning, to: name) else { return }
        func moved(_ g: [Double]) -> [Double] { (0..<4).map { t.centers[$0] + g[$0] - p.tuning.centers[$0] } }
        beginEdit(); change { $0.tuning = t; $0.gains = moved(p.gains); $0.picks = moved(p.picks) }; save(); apply()
    }
    func save() { if let d = try? JSONEncoder().encode(shelf) { store?.set(d, forKey: "shelf") } }

    private func apply() {
        var filters: [Filter] = [], trim = 0.0
        if listening, screen == .pick, let s = session {
            let g = s.option(side); filters = s.tuning.filters(g); trim = s.trim(g)
        } else if listening {
            trim = draftLevel
        } else if let p = profile {
            // Only as much headroom as this profile needs. "Original" plays equally loud.
            let peak = p.tuning.peak(p.gains)
            trim = original ? p.tuning.loudness(p.gains) - peak : -peak
            if !original { filters = p.tuning.filters(p.gains) }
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
            try p.tuning.parametricText(p.gains).write(to: txt, atomically: true, encoding: .utf8)
            try p.tuning.eqMacPreset(p.gains, name: p.name).write(to: json)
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
        case (.ready, 36), (.ready, 49), (.ready, 76): if down { start() }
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
