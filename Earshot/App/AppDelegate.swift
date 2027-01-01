import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let args = CommandLine.arguments
    private var demo: Bool { args.contains("--demo") || args.contains("--shots") || args.contains("--clicks") || args.contains("--hint") || args.contains("--motion") }
    var engine: AudioEngine!, tuner: Tuner!
    let popover = NSPopover(), backing = NSView()
    private(set) weak var openMenu: NSMenu?
    private var closedAt = Date.distantPast
    var iconButton: NSStatusBarButton? { item.button }
    var iconFrame: NSRect { item.button?.window?.frame ?? .zero }
    private var item: NSStatusItem!, changes: AnyCancellable?, keys: Any?
    private var signalSources: [DispatchSourceSignal] = []

    func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

    func applicationDidFinishLaunching(_ n: Notification) {
        let id = Bundle.main.bundleIdentifier ?? "earshot", testing = demo || args.contains("--e2e") || args.contains("--selftest")
        if !testing, let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) { other.activate(); exit(0) }
        if !testing {
            // A copy from before the app ID changed would add its EQ on top of this one.
            NSRunningApplication.runningApplications(withBundleIdentifier: PreviousAppID.id).forEach { $0.terminate() }
            PreviousAppID.bringSounds(to: .standard)
        }
        engine = AudioEngine(demo: demo)
        if let path = value("--log"), let f = fopen(path, "a") {
            engine.log = { fputs("\(Date().formatted(.iso8601)) \($0)\n", f); fflush(f) }
        }
        engine.testDevice = testing && !demo ? value("--device") : nil

        // Development: run the capture path on whatever output is current, then quit.
        if args.contains("--selftest") {
            engine.wanted = { _ in true }; engine.begin()
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { NSApp.terminate(nil) }
            return
        }
        let library: Library
        do { library = try Library(Bundle.main.resourceURL!) } catch { NSAlert(error: error).runModal(); exit(1) }
        tuner = Tuner(engine: engine, library: library, store: demo ? nil : args.contains("--e2e") ? UserDefaults(suiteName: "com.aneeshhegde.earshot.test") : .standard)
        tuner.close = { [popover] in popover.performClose(nil) }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let mark = Bundle.main.image(forResource: "MenuBar") ?? NSImage(systemSymbolName: "slider.vertical.3", accessibilityDescription: nil)
        mark?.isTemplate = true; mark?.accessibilityDescription = "Earshot"       // macOS colours it to suit the menu bar
        item.button?.image = mark
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp]); item.button?.toolTip = "Click to open Earshot. Right-click to switch sounds."

        let content = NSHostingController(rootView: RootView(tuner: tuner, engine: engine))
        content.sizingOptions = []       // fit() sets the size. Reporting a second one made the popover reopen over the menu bar
        popover.contentViewController = content
        popover.appearance = NSAppearance(named: .darkAqua); popover.hasFullSizeContent = true; popover.delegate = self
        fit()
        changes = tuner.objectWillChange.merge(with: engine.objectWillChange).receive(on: DispatchQueue.main).sink { [unowned self] in fit() }
        keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [unowned self] e in
            guard let w = popover.contentViewController?.view.window, e.window === w, !e.modifierFlags.contains(.command) else { return e }
            return tuner.key(e, typing: w.firstResponder is NSTextView) ? nil : e
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [unowned self] _ in tuner.setOriginal(false) }  // a key-up can be lost with the focus

        if let dir = value("--shots") { engine.begin(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.show(); self.shots(dir) }; return }
        if let dir = value("--hint") { engine.begin(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.show(); self.hint(dir) }; return }
        if let dir = value("--motion") { engine.begin(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.show(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.motion(dir) } }; return }
        if args.contains("--clicks") { engine.begin(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.show(); self.clicks() }; return }
        for s in [SIGTERM, SIGINT] { signal(s, SIG_IGN); let src = DispatchSource.makeSignalSource(signal: s, queue: .main); src.setEventHandler { NSApp.terminate(nil) }; src.resume(); signalSources.append(src) }

        if !testing { Updater.shared.start() }
        let e = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = e?.eventID == kAEOpenApplication && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        engine.begin()
        if !atLogin { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.show() } }   // the icon needs a moment to find its place
        if args.contains("--play") { playTest() } else if let dir = value("--e2e") { e2e(dir) }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }
    func applicationWillTerminate(_ n: Notification) { engine?.shutdown() }

    @objc private func clicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { showSounds() }
        else if popover.isShown { popover.performClose(nil) }
        else if Date().timeIntervalSince(closedAt) > 0.3 { show() }      // pressing the icon already closed it; don't open it again on release
    }

    // MARK: Quick switch
    func showSounds() {
        popover.performClose(nil)
        guard let b = item.button else { return }
        let m = sounds(); openMenu = m
        b.highlight(true); m.popUp(positioning: nil, at: NSPoint(x: 0, y: b.isFlipped ? b.bounds.height + 5 : -5), in: b); b.highlight(false)
    }
    /// Every saved sound, with the one on this output ticked.
    func sounds() -> NSMenu {
        let m = NSMenu(), current = tuner.profile?.id, speaker = engine.device?.isSpeaker ?? true
        m.autoenablesItems = false
        func add(_ title: String, _ action: Selector, on: Bool = false, _ value: Any? = nil, enabled: Bool = true) {
            let i = m.addItem(withTitle: title, action: action, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; i.representedObject = value; i.isEnabled = enabled
        }
        m.addItem(.sectionHeader(title: speaker ? "Speakers are left alone" : engine.device!.name))
        for p in tuner.shelf.profiles { add(p.name, #selector(useSound), on: p.id == current, p.id, enabled: !speaker) }
        if !tuner.shelf.profiles.isEmpty { add("No EQ", #selector(useSound), on: current == nil, enabled: !speaker) }
        add("New headphones…", #selector(newSound), enabled: !speaker)
        m.addItem(.separator())
        if current != nil { add("Pause EQ", #selector(pause), on: tuner.paused) }
        add("Open Earshot", #selector(open))
        let (waiting, installing) = MainActor.assumeIsolated { (Updater.shared.available, Updater.shared.installing) }      // menus are only made on the main thread
        if let r = waiting { add("Update to Earshot \(r.version)", #selector(update), enabled: !installing) }
        add("Quit Earshot", #selector(quit))
        return m
    }
    @objc private func useSound(_ i: NSMenuItem) { if tuner.screen != .home { tuner.cancel() }; tuner.assign(i.representedObject as? UUID) }
    @objc private func newSound() { tuner.find(); show() }
    @objc private func pause() { tuner.paused.toggle() }
    @objc private func open() { show() }
    @MainActor @objc private func update() { Updater.shared.install() }
    @objc private func quit() { NSApp.terminate(nil) }
    func show() {
        guard !popover.isShown, let b = item.button else { return }
        fit(at: true); tuner.visible = true
        NSApp.activate()
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        fit(at: true)      // showing it can lose the size
        // The popover's own grey material shows while it resizes, so put black behind everything, arrow included.
        if let frame = popover.contentViewController?.view.window?.contentView?.superview, backing.superview !== frame {
            backing.wantsLayer = true; backing.layer?.backgroundColor = .black
            backing.frame = frame.bounds; backing.autoresizingMask = [.width, .height]
            frame.addSubview(backing, positioned: .below, relativeTo: popover.contentViewController?.view.window?.contentView)
        }
    }
    func popoverWillClose(_ n: Notification) { closedAt = Date(); stopGliding() }
    func popoverDidClose(_ n: Notification) { tuner.visible = false }

    /// at once: without gliding there, as when it opens.
    private func fit(at once: Bool = false) {
        // The content also runs under the popover's margins, where the arrow is, so the size has to include them.
        let m = popover.contentViewController!.view.safeAreaInsets, inner = RootView.size(tuner)
        let size = CGSize(width: inner.width + (m.left + m.right > 0 ? m.left + m.right : 26), height: inner.height + (m.top + m.bottom > 0 ? m.top + m.bottom : 26))
        goal = size
        if once || !popover.isShown || Motion.still { stopGliding(); resize(size) }
        else if popover.contentSize != size, gliding == nil {
            height = popover.contentSize.height; speed = 0; lastFrame = nil
            gliding = popover.contentViewController!.view.displayLink(target: self, selector: #selector(glide)); gliding?.add(to: .main, forMode: .common)
        }
        // While setting up you click into your music app and answer macOS, so stay open. Otherwise close like any menu.
        let b: NSPopover.Behavior = tuner.screen == .home ? .transient : .applicationDefined
        if popover.behavior != b { popover.behavior = b }
    }

    // MARK: Window size
    /// The popover resizes in a jump or two by itself, so every frame sets the next height. A new goal on the way keeps the speed.
    private var gliding: CADisplayLink?, goal = CGSize.zero, height = 0.0, speed = 0.0, lastFrame: CFTimeInterval?
    @objc private func glide(_ link: CADisplayLink) {
        let dt = min(lastFrame.map { link.targetTimestamp - $0 } ?? link.duration, 1 / 30); lastFrame = link.targetTimestamp
        Motion.window.update(value: &height, velocity: &speed, target: goal.height, deltaTime: dt)
        if abs(height - goal.height) < 0.5, abs(speed) < 10 { stopGliding(); resize(goal) } else { resize(CGSize(width: goal.width, height: height.rounded())) }
    }
    private func stopGliding() { gliding?.invalidate(); gliding = nil }
    private func resize(_ size: CGSize) {
        guard popover.contentSize != size else { return }
        let animates = popover.animates
        popover.animates = false; popover.contentSize = size; popover.animates = animates       // only opening and closing are the system's
    }
}
