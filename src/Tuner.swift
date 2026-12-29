import AppKit
import Accelerate
import SwiftUI

struct Profile: Codable {
    var gains: [Double]; var deviceUID: String; var deviceName: String
    var picks: [Double]?     // what the listening test found, untouched by later edits
}

/// App state: which screen is showing, which sound is playing, and what is saved.
final class Tuner: ObservableObject {
    enum Screen { case start, pick, done }
    @Published private(set) var screen = Screen.start
    @Published private(set) var session = Session()
    @Published private(set) var side = 0            // which option is playing
    @Published private(set) var hovering: Int?
    @Published private(set) var profile: Profile?
    @Published private(set) var original = false    // comparing against the untouched headphones
    @Published var paused = false { didSet { apply() } }
    @Published var visible = true { didSet { if !visible { original = false }; visible ? scheduleFlip() : flip?.invalidate(); meter.run(visible); apply() } }

    let engine: AudioEngine, meter: Meter
    private var flip: Timer?
    private var target: OutputDevice?, lastPick = Date.distantPast
    private let store: UserDefaults?
    static let listen: TimeInterval = 3
    var pickGap: TimeInterval = 0.35

    init(engine: AudioEngine, store: UserDefaults?) {
        self.engine = engine; self.store = store; meter = Meter(engine)
        if let d = store?.data(forKey: "profile"), let p = try? JSONDecoder().decode(Profile.self, from: d), p.gains.count == HD6XX.axes.count {
            profile = p; screen = .done
            if p.picks?.count != p.gains.count { profile!.picks = p.gains; save() }
        }
        engine.wanted = { [weak self] in self?.wants($0) ?? false }
        engine.onSampleRate = { [weak self] in self?.apply() }
        apply()
    }

    private func wants(_ d: OutputDevice) -> Bool {
        if screen != .done && visible { return !d.isSpeaker }
        return !paused && d.uid == profile?.deviceUID
    }
    var axis: Axis { HD6XX.axes[session.round.axis] }

    // MARK: Flow
    func start() {
        guard screen == .start, engine.phase == .live else { return }
        target = engine.device; lastPick = Date()
        session = Session(); side = 0; hovering = nil; screen = .pick
        scheduleFlip(); apply()
    }
    func pick(_ s: Int?) {
        guard screen == .pick, engine.phase == .live, Date().timeIntervalSince(lastPick) > pickGap else { return }  // ignore double clicks
        lastPick = Date()
        session.pick(s); side = 0; hovering = nil
        if session.finished { finish() } else { scheduleFlip(); apply() }
    }
    func undo() {
        guard screen == .pick else { return }
        if session.canUndo { session.undo(); side = 0; scheduleFlip(); apply() } else { flip?.invalidate(); screen = .start; apply() }
    }
    private func finish() {
        flip?.invalidate()
        guard let d = target else { return }
        profile = Profile(gains: session.values, deviceUID: d.uid, deviceName: d.name, picks: session.values)
        edits = []
        paused = false; screen = .done; save(); apply()
    }
    func redo() { original = false; screen = .start; apply() }
    func cancelRedo() { if profile != nil { flip?.invalidate(); screen = .done; apply() } }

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

    func setOriginal(_ on: Bool) { if original != on, screen == .done { original = on; apply() } }
    @Published private(set) var edits: [[Double]] = []   // earlier settings, for undo
    /// Call before a change so it can be undone.
    func beginEdit() { if let g = profile?.gains, edits.last != g { edits.append(g) } }
    func undoEdit() { if let g = edits.popLast() { profile?.gains = g; save(); apply() } }
    func use(_ gains: [Double]) {
        guard profile != nil, !isUsing(gains) else { return }
        beginEdit(); profile!.gains = gains; save(); apply()
    }
    func isUsing(_ gains: [Double]) -> Bool { zip(profile?.gains ?? [], gains).allSatisfy { abs($0 - $1) < 0.01 } }
    func adjust(_ i: Int, to v: Double) {
        guard var p = profile else { return }
        let r = HD6XX.axes[i].range; p.gains[i] = min(max(v, r.lowerBound), r.upperBound); profile = p; apply()
    }
    func save() { if let p = profile, let d = try? JSONEncoder().encode(p) { store?.set(d, forKey: "profile") } }

    private func apply() {
        var filters: [Filter] = [], trim = HD6XX.sessionLevel
        if screen == .pick && visible {
            let g = session.option(side); filters = HD6XX.filters(g); trim = HD6XX.matchedTrim(g)
        } else if (screen == .done || !visible), let g = profile?.gains {
            // Only as much level as this profile needs. "Original" plays equally loud.
            let level = HD6XX.loudness(g) - HD6XX.peak(g)
            trim = original ? level : -HD6XX.peak(g)
            if !original { filters = HD6XX.filters(g) }
        }
        var p = HD6XX.params(filters, trim: trim, fs: engine.sampleRate)
        eng_set(engine.dsp, &p)
    }

    // MARK: Export
    func export(to folder: URL? = nil) {
        guard let g = profile?.gains else { return }
        let dir = folder ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("Earshot")
        let txt = dir.appendingPathComponent("HD 6XX parametric EQ.txt"), json = dir.appendingPathComponent("HD 6XX for eqMac.json")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try HD6XX.parametricText(g).write(to: txt, atomically: true, encoding: .utf8)
            try HD6XX.eqMacPreset(g).write(to: json)
            if folder == nil { NSWorkspace.shared.activateFileViewerSelecting([txt, json]) }
        } catch { NSAlert(error: error).runModal() }
    }

    // MARK: Keys
    func key(_ e: NSEvent) -> Bool {
        let down = e.type == .keyDown
        switch (screen, e.keyCode) {
        case (.done, 49): if !e.isARepeat { setOriginal(down) }
        case (.done, 51): if down { undoEdit() }
        case (_, 53): if down { NSApp.keyWindow?.orderOut(nil); visible = false }
        case (.start, 36), (.start, 49), (.start, 76): if down { start() }
        case (.pick, 123): if down, !e.isARepeat { pick(0) }
        case (.pick, 124): if down, !e.isARepeat { pick(1) }
        case (.pick, 125): if down, !e.isARepeat { pick(nil) }
        case (.pick, 49): if down, !e.isARepeat { flipNow() }
        case (.pick, 51): if down, !e.isARepeat { undo() }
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
