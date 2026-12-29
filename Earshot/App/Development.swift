import AppKit

/// Scripted runs used while building: "--shots DIR [--events]" on synthetic audio, "--e2e DIR" on real audio with throwaway settings.
extension AppDelegate {
    private var view: NSView { popover.contentViewController!.view }
    private func snap(_ path: String) {
        let v = view, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
    /// With "--screen": the window as it really looks, popover frame included.
    private func screen(_ path: String) {
        guard args.contains("--screen"), popover.isShown, let w = view.window else { return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-o", "-l\(w.windowNumber)", path]; try? p.run()
        if path.hasSuffix("-screen.png") { p.waitUntilExit() }
    }
    private func key(_ code: UInt16, _ type: NSEvent.EventType = .keyDown, _ text: String = " ") {
        guard let w = view.window else { return }
        NSApp.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
    }
    private func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
    private func rounded(_ g: [Double]?) -> [Double] { g?.map { ($0 * 100).rounded() / 100 } ?? [] }

    func shots(_ dir: String) {
        tuner.pickGap = 0
        let t = tuner!
        func type(_ s: String) { for c in s { key(0, .keyDown, String(c)) } }
        func finish(_ s: Int) { while t.screen == .pick { t.pick(s) } }
        /// Picks like someone who wants a step more bass and a step less treble.
        func answer() {
            while t.screen == .pick, let s = t.session {
                let part = s.axis, want = s.tuning.centers[part] + [2, 0, 0, -1.5][part]
                t.pick(abs(s.option(0)[part] - want) < abs(s.option(1)[part] - want) ? 0 : 1)
            }
        }
        let steps: [(String, () -> Void)] = [
            ("first", {}), ("search", { t.find() }), ("typed", { type("hd 6xx") }), ("arrow", { t.query = "airpods"; self.key(125) }), ("nothing", { t.query = "zzzz" }),
            ("silent", { self.engine.demoPlaying = false; t.query = "hd6xx"; self.key(36) }), ("ready", { self.key(36) }), ("bass", { self.key(36) }), ("bass-right", { self.key(49) }), ("second-pick", { self.key(124) }), ("third-pick", { self.key(123) }),
            ("either", { self.key(125) }), ("undo", { self.key(51) }), ("done", { while t.session?.canUndo == true { t.undo() }; answer() }), ("adjusted", { t.beginEdit(); t.adjust(0, to: 3) }), ("undone", { self.key(51) }),
            ("target", { t.hearTarget() }), ("retarget", { t.hearTarget("Diffuse field") }), ("mine", { t.hearMine() }), ("target-drag", { t.hearTarget("Harman"); t.beginEdit(); t.adjust(1, to: 0) }), ("target-undrag", { self.key(51) }),
            ("mine-edited", { t.hearMine(); t.beginEdit(); t.adjust(0, to: 3) }), ("mine-reset", { t.hearMine() }), ("original", { self.key(49) }), ("released", { self.key(49, .keyUp) }),
            ("rename", { t.renaming = true }), ("renamed", { t.rename("Late night") }), ("second", { t.find(); t.query = "airpods max"; self.key(36); t.start(); finish(0) }),
            ("unlisted", { t.find(); t.query = "Zed One"; t.chooseUnlisted() }), ("unlisted-done", { t.start(); finish(1) }),
            ("menu-second", { let m = self.sounds(); print(m.items.map { ($0.state == .on ? "*" : "") + $0.title }); m.performActionForItem(at: 2) }),
            ("menu-off", { let m = self.sounds(); m.performActionForItem(at: 4) }),
            ("menu-open", {
                func timer(_ s: Double, _ f: @escaping () -> Void) { RunLoop.main.add(Timer(timeInterval: s, repeats: false) { _ in f() }, forMode: .common) }   // the main queue waits while a menu is open
                timer(0.6) { let p = Process(), b = self.iconFrame, top = NSScreen.screens[0].frame.maxY; p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    p.arguments = ["-x", "-R\(Int(b.minX - 20)),\(Int(top - b.maxY)),300,280", "\(dir)/menu.png"]; if self.args.contains("--screen") { try? p.run() } }
                timer(1.6) { self.openMenu?.cancelTracking() }
                self.showSounds() }),
            ("reopened", { self.show() }),
            ("switch-back", { t.assign(t.shelf.profiles[0].id) }), ("none", { t.assign(nil) }), ("escape", { t.assign(t.shelf.profiles[1].id); self.key(53) })]
        func go(_ i: Int) {
            guard i < steps.count else { NSApp.terminate(nil); return }
            steps[i].1()
            for ms in [60, 120, 180] { after(Double(ms) / 1000) { self.screen("\(dir)/\(String(format: "%02d", i))-\(steps[i].0)-mid\(ms).png") } }
            after(0.9) { [self] in
                print(steps[i].0, t.screen, "round", t.session?.index ?? -1, "side", t.side, "query", t.query, "hits", t.results.count, "profile", t.profile?.name ?? "-", t.profile.map { "\($0.onTarget ? "TARGET" : "mine") \($0.target.target ?? "none")\($0.edited ? " edited" : "")" } ?? "-", rounded(t.profile?.playing.gains), "picked", rounded(t.profile?.picked.gains), "original", t.original, "edits", t.edits.count, "shown", popover.isShown, popover.contentSize, "window top minus icon bottom", (view.window?.frame.maxY ?? 0) - iconFrame.minY, "icon", iconFrame)
                if popover.isShown {
                    let path = "\(dir)/\(String(format: "%02d", i))-\(steps[i].0)"
                    snap(path + ".png")
                    screen(path + "-screen.png")
                }
                go(i + 1)
            }
        }
        after(0.8) { go(0) }
    }

    /// "--motion DIR": records every transition once, and prints when each one starts. A plain backdrop keeps the rest of the screen out of the picture.
    func motion(_ dir: String) {
        let t = tuner!, f = view.window!.frame, top = NSScreen.screens[0].frame.maxY; t.pickGap = 0
        let back = NSWindow(contentRect: NSRect(x: f.minX - 40, y: f.maxY - 760, width: f.width + 80, height: 755), styleMask: .borderless, backing: .buffered, defer: false)
        back.isReleasedWhenClosed = false; back.backgroundColor = NSColor(white: 0.22, alpha: 1); back.level = view.window!.level; back.order(.below, relativeTo: view.window!.windowNumber)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-v", "-V26", "-R\(Int(f.minX)),\(Int(top - f.maxY) + 6),\(Int(f.width)),680", "\(dir)/motion.mov"]; try? p.run()
        let steps: [(String, Double, () -> Void)] = [
            ("search", 2, { t.find() }), ("ready", 1, { t.query = "hd6xx"; self.key(36) }), ("waiting", 1, { self.engine.demoPlaying = false }), ("playing", 1, { self.engine.demoPlaying = true }),
            ("start", 1, { t.start() }), ("pick right", 4.2, { self.key(124) }), ("pick left", 1, { self.key(123) }), ("either", 1, { self.key(125) }), ("back", 1, { self.key(51) }),
            ("next part", 1, { while t.session?.axis == 0 { t.pick(1) } }), ("last pick", 1, { while t.screen == .pick { t.pick(1) } }),
            ("target", 1.5, { t.hearTarget() }), ("mine", 1, { t.hearMine() }), ("drag", 1, { t.beginEdit(); t.adjust(0, to: 0) }), ("undo", 0.6, { t.undoEdit() }), ("original", 1, { t.setOriginal(true) }), ("released", 0.6, { t.setOriginal(false) }),
            ("leave", 0.8, { t.find() }), ("turn back", 0.12, { t.cancel() })]
        let begun = Date()
        func go(_ i: Int) {
            guard i < steps.count else { after(max(1, 27.5 - Date().timeIntervalSince(begun))) { NSApp.terminate(nil) }; return }
            RunLoop.main.add(Timer(timeInterval: steps[i].1, repeats: false) { _ in print(String(format: "%.2f", Date().timeIntervalSince(begun)), steps[i].0); steps[i].2(); go(i + 1) }, forMode: .common)
        }
        go(0)
    }

    /// The first pick's cursor: what it does when left alone, and that a real hover, key or pick takes over at once.
    func hint(_ dir: String) {
        let t = tuner!; var mouse = NSPoint(x: 100, y: 100), clock = 0.8
        t.pointer = { mouse }; t.pickGap = 0
        func at(_ s: Double, _ f: @escaping () -> Void) { clock += s; after(clock, f) }
        func check(_ ok: Bool, _ what: String) { print(ok ? "ok  " : "FAIL", what) }
        func begin() { if t.screen != .home { t.cancel() }; t.find(); t.query = "hd6xx"; key(36); t.start() }
        at(0) { begin(); t.hover(0, true) }
        var seen: [String] = []
        for i in 1...46 { at(0.1) { [self] in
            let s = "\(t.hint.map { "\($0)" } ?? "none")/\(t.side)"; if seen.last != s { seen.append(s) }
            screen("\(dir)/\(String(format: "%02d", i)).png") } }
        at(0.1) { print(seen); check(seen.prefix(7) == ["none/0", "middle/0", "left/0", "right/0", "right/1", "left/1", "left/0"], "left, right, left again"); check(seen.count > 7 && seen[7] == "none/0", "then it goes away"); check(t.hovering == nil, "a resting mouse chooses nothing") }
        at(2.4) { check(t.side == 1, "sides switch by themselves afterwards"); begin() }
        at(1) { check(t.hint != nil, "shows again next time"); mouse.x += 30; t.hover(1, true); check(t.hint == nil && t.hovering == 1 && t.side == 1, "a real hover takes over") }
        at(4) { check(t.side == 1, "and holds"); begin() }
        at(1) { self.key(124); check(t.hint == nil && t.session?.index == 1, "a pick ends it"); begin() }
        at(1) { self.key(49); check(t.hint == nil && t.side == 1, "space ends it"); begin() }
        at(1) { t.back(); check(t.hint == nil && t.screen == .ready, "back ends it") }
        at(3) { check(t.hint == nil && t.side == 0, "nothing left running"); NSApp.terminate(nil) }
    }

    /// Real mouse events on the menu bar icon, on synthetic audio.
    func clicks() {
        func press(_ right: Bool = false) {
            guard let b = iconButton, let w = b.window else { return }
            let at = b.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), to: nil)
            for type in right ? [NSEvent.EventType.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp] {
                NSApp.postEvent(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false)
            }
        }
        var t = 0.0
        func at(_ wait: Double, _ f: @escaping () -> Void) { t += wait; RunLoop.main.add(Timer(timeInterval: t, repeats: false) { _ in f() }, forMode: .common) }
        func expect(_ shown: Bool, _ what: String) {
            at(0.9) {
                let gap = shown ? (self.view.window?.frame.maxY ?? 0) - self.iconFrame.minY : 4
                print(self.popover.isShown == shown && gap <= 6 ? "ok  " : "FAIL", what, shown ? "(\(gap) pt over the menu bar's edge)" : "")
            }
        }
        expect(true, "opens at launch, untuned")
        at(0.1) { press() }; expect(false, "click closes, untuned"); at(0.1) { press() }; expect(true, "click opens")
        at(0.1) { let t = self.tuner!; t.pickGap = 0; t.find(); t.query = "hd6xx"; self.key(36); t.start(); while t.screen == .pick { t.pick(0) } }
        expect(true, "tuned")
        at(0.1) { press() }; expect(false, "click closes, tuned"); at(0.1) { press() }; expect(true, "click opens again")
        at(0.1) { press(true) }
        at(0.9) { print(self.openMenu != nil && !self.popover.isShown ? "ok  " : "FAIL", "right-click swaps the dropdown for the list"); self.openMenu?.cancelTracking() }
        at(0.5) { press() }; expect(true, "click opens after the list")
        at(0.1) { self.tuner.paused = true; self.tuner.assign(self.tuner.profile!.id); print(self.tuner.paused ? "FAIL" : "ok  ", "choosing a sound resumes") }
        at(0.2) { NSApp.terminate(nil) }
    }

    /// "--e2e DIR --play": press Play on real audio, with a paused player waiting, and follow the button from Play to Start and back.
    func playTest() {
        let t = tuner!, begun = Date()
        var last = ""
        after(1) { t.find(); t.query = "hd6xx"; self.key(36) }
        after(2.5) { print("pressing Play, hearing", self.engine.hearing); self.key(36) }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [self] _ in
            let s = "hearing \(engine.hearing) phase \(engine.phase) blocked \(engine.hearsNothing) \(t.screen)"
            if s != last { last = s; print(String(format: "%.1f", Date().timeIntervalSince(begun)), s) }
        }
        RunLoop.main.add(timer, forMode: .common)
        after(16) { NSApp.terminate(nil) }
    }

    /// Tune on one output, switch to a second one, tune there, and check the right sound follows each output.
    func e2e(_ dir: String) {
        let t = tuner!, second = value("--second"), home = value("--device")
        func say(_ s: String) { engine.log("E2E \(s): screen=\(t.screen) phase=\(engine.phase) device=\(engine.device?.name ?? "-") profile=\(t.profile?.name ?? "-") gains=\(rounded(t.profile?.playing.gains))") }
        func live(_ tries: Int = 40, _ f: @escaping () -> Void) { engine.phase == .live || tries == 0 ? f() : after(0.25) { live(tries - 1, f) } }
        func tune(_ q: String, _ keys: [UInt16], _ f: @escaping () -> Void) {
            t.find(); t.query = q; key(36)
            live { say("ready"); self.key(36)
                func next(_ n: Int) { if t.screen == .pick, n < 60 { self.key(keys[n % keys.count]); self.after(0.5) { next(n + 1) } } else { say("tuned \(q)"); f() } }
                self.after(0.5) { next(0) } }
        }
        func move(_ name: String?, _ f: @escaping () -> Void) {
            if let d = engine.devices.first(where: { $0.name == name }) { engine.select(d) }
            after(0.5) { live { say("moved"); f() } }
        }
        after(2) { [self] in
            say("launched")
            if !t.shelf.profiles.isEmpty { live { say("restored"); self.after(2) { NSApp.terminate(nil) } }; return }
            tune("hd6xx", [123, 124, 124]) { [self] in
                let start = Date(); t.beginEdit()
                for k in 0..<200 { t.adjust(k % 4, to: t.profile!.picked.tuning.centers[k % 4] + sin(Double(k))) }
                t.save(); say("200 changes in \(Date().timeIntervalSince(start)) s"); snap("\(dir)/e2e-final.png"); t.export(to: URL(fileURLWithPath: dir))
                key(49); say("original=\(t.original)"); key(53)
                after(1) { say("closed, original=\(t.original)")
                    guard second != nil else { NSApp.terminate(nil); return }
                    move(second) { self.show(); tune("wh-1000xm5", [124]) { self.key(53)
                        move(home) { move(second) { move(home) { NSApp.terminate(nil) } } } } } }
            }
        }
    }
}
