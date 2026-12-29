import AppKit
import CoreAudio

struct OutputDevice: Equatable, Identifiable {
    let id: AudioObjectID, uid: String, name: String, transport: UInt32
    var jack = false        // something is plugged into the headphone socket; its name depends on the Mac’s language
    var isSpeaker: Bool { transport == kAudioDeviceTransportTypeBuiltIn && !jack && !name.localizedCaseInsensitiveContains("headphone") }
}

private func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}
private func read<T>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ initial: T, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T {
    var a = address(s, scope), v = initial, n = UInt32(MemoryLayout<T>.size)
    return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0) } == noErr ? v : initial
}
private func readString(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> String {
    var a = address(s), v: Unmanaged<CFString>?, n = UInt32(MemoryLayout<CFString?>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr, let v else { return "" }
    return v.takeRetainedValue() as String
}
private func readIDs(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
    var a = address(s, scope), n: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
    var v = [AudioObjectID](repeating: 0, count: Int(n) / 4)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr else { return [] }
    return v
}
private let system = AudioObjectID(kAudioObjectSystemObject)

/// Captures what the Mac is playing, runs it through the EQ, and plays it on the same output.
/// Normal sound is only replaced once real audio has been captured, so a missing permission can never mute the Mac.
final class AudioEngine: ObservableObject {
    enum Phase { case idle, probing, live }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var device: OutputDevice?
    @Published private(set) var devices: [OutputDevice] = []
    @Published private(set) var hearsNothing = false      // something plays, but only silence arrives
    @Published private(set) var eqMacRunning = false
    @Published private(set) var silent = false            // connected, but the music has stopped
    var hearing: Bool { phase == .live && !silent }

    /// Set by the app: should the EQ be active on this output right now?
    var wanted: (OutputDevice) -> Bool = { _ in false }
    var onSampleRate: () -> Void = {}
    var onDevice: () -> Void = {}       // called before anything starts on the new output, so its own EQ is ready
    let dsp = eng_new()!
    private(set) var sampleRate = 48000.0

    /// A class on purpose: as a struct, copies made by the optimiser (Swift 6.4) over-released `uid` and crashed the app.
    private final class Running {
        let tap, aggregate: AudioObjectID, proc: AudioDeviceIOProcID, uid: String, rate: Double
        init(tap: AudioObjectID, aggregate: AudioObjectID, proc: @escaping AudioDeviceIOProcID, uid: String, rate: Double) {
            self.tap = tap; self.aggregate = aggregate; self.proc = proc; self.uid = uid; self.rate = rate
        }
    }
    private var running: Running?
    private var busy = false, proven = false, retryAt = Date.distantPast
    private var phaseStart = Date(), lastSound = Date()
    private let queue = DispatchQueue(label: "earshot.audio")
    private var timer: Timer?
    private let demo: Bool
    var log: (String) -> Void = { _ in }
    var testDevice: String?    // development: run on this output without changing the system default

    init(demo: Bool) { self.demo = demo }

    func begin() {
        if demo { startDemo(); return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
        tick()
    }

    /// Resume whatever the listener last played, or bring up a music app if there is nothing to resume.
    func play() {
        if demo { demoPlaying = true; return }
        guard !starting else { return }
        starting = true; Player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self else { return }
            starting = false
            if !othersPlaying { Player.open() }
        }
    }
    private var starting = false
    var demoPlaying = true { didSet { phase = demoPlaying ? .live : .idle } }

    func select(_ d: OutputDevice) {
        if testDevice != nil { testDevice = d.name; tick(); return }
        var a = address(kAudioHardwarePropertyDefaultOutputDevice), id = d.id
        AudioObjectSetPropertyData(system, &a, 0, nil, 4, &id)
        tick()
    }

    /// Best guess at where the headphones are plugged in.
    var suggestion: OutputDevice? {
        let systemOut = read(system, kAudioHardwarePropertyDefaultSystemOutputDevice, AudioObjectID(0))
        let usable = devices.filter { !$0.isSpeaker && $0.transport != kAudioDeviceTransportTypeDisplayPort && $0.transport != kAudioDeviceTransportTypeHDMI }
        return usable.first { $0.id == systemOut } ?? usable.first
    }

    private func refreshDevices() {
        let hidden = [kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeVirtual]
        let list = readIDs(system, kAudioHardwarePropertyDevices).compactMap { id -> OutputDevice? in
            guard !readIDs(id, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).isEmpty else { return nil }
            let t = read(id, kAudioDevicePropertyTransportType, UInt32(0))
            return hidden.contains(t) ? nil : OutputDevice(id: id, uid: readString(id, kAudioDevicePropertyDeviceUID), name: readString(id, kAudioObjectPropertyName), transport: t,
                                                          jack: read(id, kAudioDevicePropertyDataSource, UInt32(0), kAudioObjectPropertyScopeOutput) == 0x6864_706e)   // "hdpn"
        }
        if list != devices { devices = list }
        let current = read(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
        let d = list.first { testDevice == nil ? $0.id == current : $0.name == testDevice }
        if d != device { let moved = d?.uid != device?.uid; device = d; if moved { onDevice() } }
        let eqm = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.bitgapp.eqmac").isEmpty
        if eqm != eqMacRunning { eqMacRunning = eqm }
    }

    private func ownProcess() -> AudioObjectID {
        var a = address(kAudioHardwarePropertyTranslatePIDToProcessObject), pid = getpid(), id = AudioObjectID(0), n: UInt32 = 4
        AudioObjectGetPropertyData(system, &a, 4, &pid, &n, &id)
        return id
    }
    private var othersPlaying: Bool {
        let me = ownProcess()
        return readIDs(system, kAudioHardwarePropertyProcessObjectList).contains {
            $0 != me && read($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0
        }
    }

    private func tick() {
        guard !busy else { return }
        refreshDevices()
        var target: OutputDevice?
        if let d = device, !eqMacRunning, wanted(d) { target = d }
        if let r = running {
            guard let target, target.uid == r.uid, read(target.id, kAudioDevicePropertyNominalSampleRate, r.rate) == r.rate else { stop(); return }
            let peak = eng_take_peak(dsp), now = Date()
            if peak > 1e-5 { lastSound = now }
            let quiet = now.timeIntervalSince(lastSound) > 2       // longer than the gap between songs
            if quiet != silent { silent = quiet }
            switch phase {
            case .probing:
                log("probe peak \(peak)")
                if peak > 1e-5 { proven = true; hearsNothing = false; log("probe heard audio, peak \(peak)"); stop(); }
                else if now.timeIntervalSince(phaseStart) > 4 { if othersPlaying { if !hearsNothing { hearsNothing = true } } else { stop() } }
            case .live:
                log("live peak \(peak)")
                // Let the Mac sleep: release the output when nothing has played for a while.
                if now.timeIntervalSince(lastSound) > 20, !othersPlaying { stop() }
            case .idle: break
            }
        } else if let target, othersPlaying {
            if Date() > retryAt { start(target, live: proven) }
        } else if hearsNothing { hearsNothing = false }
    }

    private func start(_ d: OutputDevice, live: Bool) {
        busy = true
        let me = ownProcess(), dsp = dsp, id = d.id, uid = d.uid
        log("start \(d.name) live=\(live)")
        queue.async { [weak self] in
            let result = Self.open(id, uid, excluding: me, live: live, dsp: dsp)
            DispatchQueue.main.async { self?.opened(result.running, result.note, live: live) }
        }
    }

    private func opened(_ r: Running?, _ note: String, live: Bool) {
        busy = false; running = r; phaseStart = Date(); lastSound = Date(); silent = false
        phase = r == nil ? .idle : live ? .live : .probing
        log(note)
        guard let r else { hearsNothing = true; retryAt = Date().addingTimeInterval(2); return }
        if r.rate != sampleRate { sampleRate = r.rate; onSampleRate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            var c = [CChar](repeating: 0, count: 200); eng_layout(self.dsp, &c, 200); self.log(String(cString: c))
        }
    }

    private static func open(_ id: AudioObjectID, _ uid: String, excluding me: AudioObjectID, live: Bool, dsp: OpaquePointer) -> (running: Running?, note: String) {
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: me == 0 ? [] : [me])
        desc.uuid = UUID(); desc.name = "Earshot"; desc.isPrivate = true
        desc.muteBehavior = live ? .mutedWhenTapped : .unmuted
        var tap = AudioObjectID(0), agg = AudioObjectID(0), proc: AudioDeviceIOProcID?
        var err = AudioHardwareCreateProcessTap(desc, &tap)
        guard err == noErr else { return (nil, "tap error \(err)") }
        let spec: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Earshot", kAudioAggregateDeviceUIDKey: "earshot." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: uid, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid, kAudioSubDeviceInputChannelsKey: 0]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: desc.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        err = AudioHardwareCreateAggregateDevice(spec as CFDictionary, &agg)
        guard err == noErr else { AudioHardwareDestroyProcessTap(tap); return (nil, "aggregate error \(err)") }
        let rate = read(id, kAudioDevicePropertyNominalSampleRate, 48000.0)
        eng_reset(dsp, rate, !live)
        err = AudioDeviceCreateIOProcID(agg, eng_ioproc, UnsafeMutableRawPointer(dsp), &proc)
        if err == noErr, let proc {
            onlyReadTap(agg, proc)
            err = AudioDeviceStart(agg, proc)
            if err == noErr { return (Running(tap: tap, aggregate: agg, proc: proc, uid: uid, rate: rate), "running at \(rate) Hz") }
            AudioDeviceDestroyIOProcID(agg, proc)
        }
        AudioHardwareDestroyAggregateDevice(agg); AudioHardwareDestroyProcessTap(tap)
        return (nil, "start error \(err)")
    }

    /// Switch off the interface's microphone streams. The tap is the last input stream.
    private static func onlyReadTap(_ agg: AudioObjectID, _ proc: AudioDeviceIOProcID) {
        var a = address(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(agg, &a, 0, nil, &n) == noErr, n > 0 else { return }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16); defer { raw.deallocate() }
        raw.storeBytes(of: unsafeBitCast(proc, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        guard AudioObjectGetPropertyData(agg, &a, 0, nil, &n, raw) == noErr else { return }
        let count = Int(raw.load(fromByteOffset: 8, as: UInt32.self))
        for i in 0..<count { raw.storeBytes(of: i == count - 1 ? 1 : 0, toByteOffset: 12 + 4 * i, as: UInt32.self) }
        AudioObjectSetPropertyData(agg, &a, 0, nil, n, raw)
    }

    private func stop() {
        guard let r = running else { return }
        running = nil; phase = .idle; busy = true
        queue.async { [weak self] in
            Self.close(r)
            DispatchQueue.main.async { self?.busy = false; self?.log("stopped"); self?.tick() }
        }
    }
    private static func close(_ r: Running) {
        AudioDeviceStop(r.aggregate, r.proc); AudioDeviceDestroyIOProcID(r.aggregate, r.proc)
        AudioHardwareDestroyAggregateDevice(r.aggregate); AudioHardwareDestroyProcessTap(r.tap)
    }
    func shutdown() {
        timer?.invalidate()
        // Opening can be stuck behind the permission prompt. macOS cleans up after us if so.
        let idle = DispatchSemaphore(value: 0); queue.async { idle.signal() }
        guard idle.wait(timeout: .now() + 1) == .success else { return }
        if let r = running { running = nil; Self.close(r) }
    }

    /// Silent synthetic beat for UI work: no capture, no output.
    private func startDemo() {
        let d = OutputDevice(id: 1, uid: "demo", name: "Scarlett Solo USB", transport: kAudioDeviceTransportTypeUSB)
        devices = [d]; device = d; phase = .live
        var n = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [dsp, unowned self] _ in
            var x = [Float](repeating: 0, count: 960), l = Float(0)
            if demoPlaying { for i in 0..<960 {
                let t = Double(n + i) / 48000, beat = t.truncatingRemainder(dividingBy: 0.5)
                l += 0.06 * (Float.random(in: -1...1) - l)
                x[i] = Float(sin(2 * .pi * 55 * t) * exp(-beat * 7) * 0.4) + l * 0.5 + Float.random(in: -1...1) * Float(0.05 * exp(-beat * 12) + 0.01)
            } }
            n += 960
            eng_process(dsp, x, x, 1, nil, nil, 1, 960)
        }
        RunLoop.main.add(timer!, forMode: .common)
    }
}
