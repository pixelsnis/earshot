import AppKit
import Combine
import ServiceManagement
import SwiftUI

final class Panel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onResign: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); onResign() }
    override func sendEvent(_ e: NSEvent) {
        if (e.type == .keyDown || e.type == .keyUp), !e.modifierFlags.contains(.command), onKey(e) { return }
        super.sendEvent(e)
    }
}

final class HostingView: NSHostingView<RootView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let args = CommandLine.arguments
    private var demo: Bool { args.contains("--demo") || args.contains("--shots") }
    private var engine: AudioEngine!, tuner: Tuner!, panel: Panel!, item: NSStatusItem!
    private var resize: AnyCancellable?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        let id = Bundle.main.bundleIdentifier ?? "earshot"
        if !demo, let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) { other.activate(); exit(0) }
        engine = AudioEngine(demo: demo)
        if let i = args.firstIndex(of: "--log"), i + 1 < args.count, let f = fopen(args[i + 1], "a") {
            engine.log = { fputs("\(Date().formatted(.iso8601)) \($0)\n", f); fflush(f) }
        }
        tuner = Tuner(engine: engine, store: demo ? nil : args.contains("--e2e") ? UserDefaults(suiteName: "local.earshot.test") : .standard)

        panel = Panel(contentRect: NSRect(origin: .zero, size: RootView.size(tuner.screen)), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.hidesOnDeactivate = false; panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = HostingView(rootView: RootView(tuner: tuner, engine: engine))
        panel.onKey = { [tuner] in tuner!.key($0) }
        panel.onResign = { [tuner] in tuner!.setOriginal(false) }   // a key-up can be lost with the focus
        let size = panel.frame.size
        if let s = NSScreen.main?.visibleFrame { panel.setFrameOrigin(NSPoint(x: s.midX - size.width / 2, y: s.maxY - size.height - 24)) }
        resize = tuner.$screen.dropFirst().receive(on: DispatchQueue.main).sink { [unowned self] in fit($0) }

        // Development: run the capture path on whatever output is current, then quit.
        if args.contains("--selftest") {
            engine.wanted = { _ in true }
            if let i = args.firstIndex(of: "--device"), i + 1 < args.count { engine.testDevice = args[i + 1] }
            engine.begin()
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { NSApp.terminate(nil) }
            return
        }
        if let i = args.firstIndex(of: "--shots"), i + 1 < args.count { engine.begin(); shots(args[i + 1]); return }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "slider.vertical.3", accessibilityDescription: "Earshot")
        item.menu = NSMenu(); item.menu!.delegate = self
        for s in [SIGTERM, SIGINT] { signal(s, SIG_IGN); let src = DispatchSource.makeSignalSource(signal: s, queue: .main); src.setEventHandler { NSApp.terminate(nil) }; src.resume(); signalSources.append(src) }

        let e = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = e?.eventID == kAEOpenApplication && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if atLogin && tuner.profile != nil { tuner.visible = false } else { show() }
        engine.begin()
        if let i = args.firstIndex(of: "--e2e"), i + 1 < args.count { e2e(args[i + 1]) }
    }

    /// Development: the normal launch with real audio and throwaway settings, driven by key events.
    private func e2e(_ dir: String) {
        func say(_ s: String) { engine.log("E2E \(s) screen=\(tuner.screen) phase=\(engine.phase) gains=\(tuner.profile?.gains.map { ($0 * 100).rounded() / 100 } ?? [])") }
        func snap(_ n: String) { let v = panel.contentView!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/e2e-\(n).png")) }
        func key(_ c: UInt16, _ t: NSEvent.EventType = .keyDown) { panel.sendEvent(NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: c)!) }
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        if let i = args.firstIndex(of: "--device"), i + 1 < args.count { engine.testDevice = args[i + 1] }
        after(0.8) { snap(self.tuner.profile == nil ? "first" : "restored") }
        after(4) { [self] in
            say("after launch")
            guard tuner.profile == nil else { after(4) { say("restored"); NSApp.terminate(nil) }; return }
            key(36)
            func pickNext(_ n: Int) {
                if tuner.screen == .pick, n < 20 { key(n % 3 == 0 ? 123 : 124); after(0.5) { pickNext(n + 1) }; return }
                say("picked"); let t = Date()
                func drag(_ k: Int) { if k < 100 { tuner.adjust(k % 4, to: HD6XX.axes[k % 4].center + sin(Double(k))); after(0.01) { drag(k + 1) }; return }
                    tuner.save(); say("100 drags in \(Date().timeIntervalSince(t)) s"); snap("final"); tuner.export(to: URL(fileURLWithPath: dir))
                    key(49); say("original=\(tuner.original)"); key(53); say("hidden original=\(tuner.original)")
                    after(4) { say("hidden 4 s"); NSApp.terminate(nil) } }
                drag(0)
            }
            after(0.5) { pickNext(0) }
        }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }
    func applicationWillTerminate(_ n: Notification) { engine?.shutdown() }

    /// The last screen is taller. Grow downwards from the same top edge, but stay on screen.
    private func fit(_ screen: Tuner.Screen) {
        let size = RootView.size(screen); var f = panel.frame
        f.origin.y = f.maxY - size.height; f.size = size
        if let s = (panel.screen ?? .main)?.visibleFrame { f.origin.y = min(max(f.origin.y, s.minY + 8), max(s.minY + 8, s.maxY - size.height)) }
        panel.setFrame(f, display: true); panel.invalidateShadow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.panel.invalidateShadow() }
    }

    @objc private func show() { tuner.visible = true; panel.makeKeyAndOrderFront(nil) }
    @objc private func togglePause() { tuner.paused.toggle() }
    @objc private func toggleLogin() {
        do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } }
        catch { NSAlert(error: error).runModal() }
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ a: Selector, on: Bool = false) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: ""); i.state = on ? .on : .off; if a != #selector(NSApplication.terminate(_:)) { i.target = self } }
        add("Open Earshot", #selector(show))
        if tuner.profile != nil { add("Pause EQ", #selector(togglePause), on: tuner.paused) }
        m.addItem(.separator())
        add("Open at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        add("Quit Earshot", #selector(NSApplication.terminate(_:)))
    }

    /// Development: walk the whole flow on synthetic audio and save each screen.
    private func shots(_ dir: String) {
        panel.orderFrontRegardless(); tuner.meter.run(true); tuner.pickGap = 0
        var n = 0
        func snap(_ name: String) {
            let v = panel.contentView!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(String(format: "%02d", n))-\(name).png")); n += 1
        }
        func key(_ code: UInt16, _ type: NSEvent.EventType = .keyDown) {
            panel.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: code)!)
        }
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) { // y from the top
            panel.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: panel.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
        func click(_ x: CGFloat, _ y: CGFloat) { mouse(.leftMouseDown, x, y); mouse(.leftMouseUp, x, y) }
        func state(_ s: String) { print(s, tuner.screen, tuner.session.index, tuner.session.queue.count, tuner.side, tuner.profile?.gains.map { ($0 * 100).rounded() / 100 } ?? [], tuner.original, panel.frame.origin) }
        if args.contains("--events") {
            let s: [(String, () -> Void)] = [("return starts", { key(36) }), ("space flips", { key(49) }), ("right picks", { key(124) }), ("left picks", { key(123) }),
                ("down = same", { key(125) }), ("delete undoes", { key(51) }), ("click left", { click(90, 170) }), ("click right", { click(350, 100) }), ("click same", { click(220, 170) }),
                ("finish", { while self.tuner.screen == .pick { self.tuner.pick(0) } }), ("drag bass up", { let y = CGFloat(345); mouse(.leftMouseDown, 40, y); mouse(.leftMouseDragged, 70, y); mouse(.leftMouseDragged, 104, y); mouse(.leftMouseUp, 104, y) }),
                ("harman", { click(320, 290) }), ("undo to dragged", { key(51) }), ("undo drag", { key(51) }), ("drag 2", { let y = CGFloat(345); mouse(.leftMouseDown, 40, y); mouse(.leftMouseDragged, 104, y); mouse(.leftMouseUp, 104, y) }), ("my picks", { click(120, 290) }),
                ("space down", { key(49) }), ("space up", { key(49, .keyUp) }), ("redo", { click(376, 36) }), ("cancel redo", { click(405, 36) }), ("escape hides", { key(53) })]
            func next(_ i: Int) { guard i < s.count else { NSApp.terminate(nil); return }; s[i].1(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { state(s[i].0); next(i + 1) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { state("start"); next(0) }
            return
        }
        let steps: [(String, () -> Void)] = [("start", {}), ("bass", { self.tuner.start() }), ("bass-right", { self.tuner.flipNow() }), ("warmth", { self.tuner.pick(0) }),
            ("vocals", { self.tuner.pick(1) }), ("treble", { self.tuner.pick(nil) }), ("undo", { self.tuner.undo() }), ("treble2", { self.tuner.pick(0) }),
            ("fine", { self.tuner.pick(1) }), ("done", { while self.tuner.screen == .pick { self.tuner.pick(1) } }),
            ("adjusted", { self.tuner.adjust(0, to: 3) }), ("harman", { self.tuner.use(HD6XX.centers) }), ("original", { self.tuner.setOriginal(true) })]
        func go(_ i: Int) {
            guard i < steps.count else { NSApp.terminate(nil); return }
            steps[i].1(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { snap(steps[i].0); go(i + 1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { go(0) }
    }
}

let app = NSApplication.shared, delegate = App()
app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
