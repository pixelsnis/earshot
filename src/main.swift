import AppKit
import Combine
import SwiftUI

final class HostingController: NSHostingController<RootView> {}

final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let args = CommandLine.arguments
    private var demo: Bool { args.contains("--demo") || args.contains("--shots") }
    var engine: AudioEngine!, tuner: Tuner!
    let popover = NSPopover(), backing = NSView()
    private var item: NSStatusItem!, changes: AnyCancellable?, keys: Any?
    private var signalSources: [DispatchSourceSignal] = []

    func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

    func applicationDidFinishLaunching(_ n: Notification) {
        let id = Bundle.main.bundleIdentifier ?? "earshot", testing = demo || args.contains("--e2e") || args.contains("--selftest")
        if !testing, let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) { other.activate(); exit(0) }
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
        tuner = Tuner(engine: engine, library: library, store: demo ? nil : args.contains("--e2e") ? UserDefaults(suiteName: "local.earshot.test") : .standard)
        tuner.close = { [popover] in popover.performClose(nil) }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "slider.vertical.3", accessibilityDescription: "Earshot")
        item.button?.target = self; item.button?.action = #selector(toggle)

        popover.contentViewController = HostingController(rootView: RootView(tuner: tuner, engine: engine))
        popover.appearance = NSAppearance(named: .darkAqua); popover.hasFullSizeContent = true; popover.delegate = self
        popover.contentSize = RootView.size(tuner)
        changes = tuner.objectWillChange.merge(with: engine.objectWillChange).receive(on: DispatchQueue.main).sink { [unowned self] in fit() }
        keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [unowned self] e in
            guard let w = popover.contentViewController?.view.window, e.window === w, !e.modifierFlags.contains(.command) else { return e }
            return tuner.key(e, typing: w.firstResponder is NSTextView) ? nil : e
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [unowned self] _ in tuner.setOriginal(false) }  // a key-up can be lost with the focus

        if let dir = value("--shots") { engine.begin(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.show(); self.shots(dir) }; return }
        for s in [SIGTERM, SIGINT] { signal(s, SIG_IGN); let src = DispatchSource.makeSignalSource(signal: s, queue: .main); src.setEventHandler { NSApp.terminate(nil) }; src.resume(); signalSources.append(src) }

        let e = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = e?.eventID == kAEOpenApplication && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        engine.begin()
        if !atLogin { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.show() } }   // the icon needs a moment to find its place
        if let dir = value("--e2e") { e2e(dir) }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }
    func applicationWillTerminate(_ n: Notification) { engine?.shutdown() }

    @objc private func toggle() { popover.isShown ? popover.performClose(nil) : show() }
    func show() {
        guard !popover.isShown, let b = item.button else { return }
        fit(); tuner.visible = true
        NSApp.activate()
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        // The popover's own grey material shows while it resizes, so put black behind everything, arrow included.
        if backing.superview == nil, let frame = popover.contentViewController?.view.window?.contentView?.superview {
            backing.wantsLayer = true; backing.layer?.backgroundColor = .black
            backing.frame = frame.bounds; backing.autoresizingMask = [.width, .height]
            frame.addSubview(backing, positioned: .below, relativeTo: popover.contentViewController?.view.window?.contentView)
        }
    }
    func popoverDidClose(_ n: Notification) { tuner.visible = false }

    private func fit() {
        let size = RootView.size(tuner)
        if popover.contentSize != size { popover.contentSize = size }
        // While setting up you click into your music app and answer macOS, so stay open. Otherwise close like any menu.
        let b: NSPopover.Behavior = tuner.screen == .home && tuner.profile != nil ? .transient : .applicationDefined
        if popover.behavior != b { popover.behavior = b }
    }
}

let app = NSApplication.shared, delegate = App()
app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
