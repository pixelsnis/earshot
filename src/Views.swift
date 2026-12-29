import ServiceManagement
import SwiftUI

private let accents: [Color] = [
    Color(red: 1.00, green: 0.48, blue: 0.20), // bass
    Color(red: 0.96, green: 0.40, blue: 0.72), // warmth
    Color(red: 0.42, green: 0.90, blue: 0.96), // vocals
    Color(red: 1.00, green: 0.90, blue: 0.32), // treble
]
private let quiet = Color(white: 0.62)

/// Corners nest: every inner radius is the radius around it minus the gap between them.
private enum Shape {
    static let window: CGFloat = if #available(macOS 26, *) { 20 } else { 10 }     // the system popover's own corner
    static let padding: CGFloat = 10
    static let box = inside(window, padding)
    static func inside(_ outer: CGFloat, _ gap: CGFloat) -> CGFloat { max(5, outer - gap) }
    static func rect(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}
private extension View {
    /// Text and graphics sit a little further in than boxes, in line with the text inside a list row.
    func inset() -> some View { padding(.horizontal, 8) }
}

struct RootView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var still

    static func size(_ t: Tuner) -> CGSize {
        let height: CGFloat = switch t.screen {
        case .search: 380
        case .home: if let p = t.profile, !t.engine.eqMacRunning { 490 + 21 * CGFloat(p.tuning.fixed.count + 5) } else { 194 }
        default: 194
        }
        return CGSize(width: 408, height: height)
    }
    private var page: String { "\(tuner.screen) \(tuner.session?.index ?? 0) \(tuner.profile?.id.uuidString ?? "")" }

    var body: some View {
        ZStack {
            switch tuner.screen {
            case .home:
                if engine.eqMacRunning { EqMacView().transition(swap) }
                else if let p = tuner.profile { ProfileView(tuner: tuner, engine: engine, profile: p).id(p.id).transition(swap) }
                else { UntunedView(tuner: tuner, engine: engine).transition(swap) }
            case .search: SearchView(tuner: tuner).transition(swap)
            case .ready: ReadyView(tuner: tuner, engine: engine).transition(swap)
            case .pick: if let s = tuner.session { PickView(tuner: tuner, engine: engine, session: s).id(s.index).transition(swap) }
            }
        }
        .padding(.top, 4).padding(Shape.padding)
        .frame(width: Self.size(tuner).width, height: Self.size(tuner).height)
        .background(Color.black.ignoresSafeArea())
        .animation(still ? nil : .smooth(duration: 0.28), value: page)
        .environment(\.colorScheme, .dark)
    }
    private var swap: AnyTransition { still ? .opacity : AnyTransition(.blurReplace) }
}

private struct Title: View {
    let text: String
    var color = Color.white
    init(_ t: String, color: Color = .white) { text = t; self.color = color }
    var body: some View { Text(text).font(.system(size: 20, weight: .semibold)).foregroundStyle(color).lineLimit(1).contentTransition(.opacity) }
}

// MARK: Home, nothing tuned for this output

struct EqMacView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Title("Quit eqMac first"); Spacer(); AppMenu() }.frame(height: 28).inset()
            Text("Two EQs at once would both change your sound.").font(.system(size: 13)).foregroundStyle(quiet).padding(.top, 6).inset()
            Spacer(minLength: 0)
            BoxButton(title: "Quit eqMac", color: accents[0], filled: true) {
                NSRunningApplication.runningApplications(withBundleIdentifier: "com.bitgapp.eqmac").forEach { $0.terminate() }
            }
        }
    }
}

struct UntunedView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    private var speaker: Bool { engine.device?.isSpeaker ?? true }
    private var first: Bool { tuner.shelf.profiles.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Title(speaker ? "Where are your headphones?" : "Find your sound")
                Spacer()
                AppMenu(tuner: tuner)
            }
            .frame(height: 28).inset()
            OutputLine(engine: engine, before: "No EQ on ").padding(.top, 6).inset()
            Spacer(minLength: 0)
            Bars(meter: tuner.meter, color: accents[0], active: !speaker, copies: 2).frame(height: 40).inset()
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                if speaker {
                    if let s = engine.suggestion { BoxButton(title: s.name, color: accents[0], filled: true) { engine.select(s) } }
                    OutputMenu(engine: engine, title: engine.suggestion == nil ? "Choose output" : "Other")
                } else {
                    BoxButton(title: first ? "Choose headphones" : "New headphones", color: accents[0], filled: true) { tuner.find() }
                    if !first {
                        BoxMenu(title: "Use a saved sound") { ForEach(tuner.shelf.profiles) { p in Button(p.name) { tuner.assign(p.id) } } }
                    }
                }
            }
        }
    }
}

// MARK: Setup

struct SearchView: View {
    @ObservedObject var tuner: Tuner
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(quiet)
                TextField("Search headphones", text: $tuner.query).textFieldStyle(.plain).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    .focused($focused).autocorrectionDisabled()
                IconButton(symbol: "xmark", label: "Cancel") { tuner.cancel() }.padding(.trailing, -6)
            }
            .frame(height: 28).inset()
            VStack(spacing: 2) {
                ForEach(Array(tuner.results.enumerated()), id: \.element.id) { i, h in
                    Button { tuner.choose(h) } label: {
                        HStack(spacing: 12) {
                            Text(h.name).font(.system(size: 14, weight: .medium)).foregroundStyle(.white).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            Text(h.source).font(.system(size: 12)).foregroundStyle(quiet).lineLimit(1).fixedSize()
                        }
                        .inset().frame(height: 38)
                        .background(Color(white: i == tuner.choice ? 0.17 : 0), in: Shape.rect(Shape.box)).contentShape(Rectangle())
                    }
                    .buttonStyle(Press()).onHover { if $0 { tuner.choice = i } }
                    .accessibilityLabel("\(h.name), measured by \(h.source)")
                }
            }
            .padding(.top, 10)
            if tuner.results.isEmpty {
                Text(tuner.query.isEmpty ? "\(tuner.library.headphones.count.formatted()) headphones and earphones" : "Not in the library")
                    .font(.system(size: 13)).foregroundStyle(quiet).inset()
            }
            Spacer(minLength: 0)
            BoxButton(title: "Mine isn’t listed", color: .white, filled: false) { tuner.chooseUnlisted() }
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}

struct ReadyView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine

    private enum State { case speakers, blocked, waiting, ready }
    private var state: State {
        if engine.device?.isSpeaker ?? true { return .speakers }
        if engine.phase == .live { return .ready }
        return engine.hearsNothing ? .blocked : .waiting
    }
    private var title: String {
        switch state {
        case .speakers: "Where are your headphones?"
        case .blocked: "Can’t hear your music"
        case .waiting: "Play a song you know well"
        case .ready: "Pick the side you like"
        }
    }
    private var targets: [Target] { tuner.library.targets(tuner.draft?.rig) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Title(title); Spacer(); IconButton(symbol: "chevron.left", label: "Back") { tuner.back() }.padding(.trailing, -6) }.frame(height: 28).inset()
            Group {
                if state == .waiting, tuner.shelf.profiles.isEmpty { Text("macOS will ask to share your Mac’s audio. Nothing is recorded or sent.") }
                else { OutputLine(engine: engine, before: "\(tuner.draft?.headphone ?? "") on ") }
            }
            .font(.system(size: 13)).foregroundStyle(quiet).lineLimit(1).padding(.top, 6).inset()
            Spacer(minLength: 0)
            Bars(meter: tuner.meter, color: accents[0], active: true, copies: 2).frame(height: 40).inset()
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                switch state {
                case .speakers:
                    if let s = engine.suggestion { BoxButton(title: s.name, color: accents[0], filled: true) { engine.select(s) } }
                    OutputMenu(engine: engine, title: engine.suggestion == nil ? "Choose output" : "Other")
                case .blocked:
                    BoxButton(title: "Allow audio access", color: accents[0], filled: true) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
                    }
                case .waiting, .ready:
                    BoxButton(title: "Start", color: accents[0], filled: state == .ready) { tuner.start() }.disabled(state != .ready)
                    if !targets.isEmpty {
                        BoxMenu(title: "Target: \(tuner.draft?.target ?? "")") { TargetItems(targets: targets, current: tuner.draft?.target) { tuner.aim($0) } }
                    }
                }
            }
        }
    }
}

/// Each target with a plain sentence about how it sounds.
struct TargetItems: View {
    let targets: [Target], current: String?, action: (String) -> Void
    var body: some View {
        ForEach(targets, id: \.name) { t in
            Toggle(isOn: Binding(get: { t.name == current }, set: { _ in action(t.name) })) { Text(t.name); Text(t.note) }
        }
    }
}

// MARK: Pick

struct PickView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    let session: Session
    private var color: Color { accents[session.round.axis] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(engine.phase == .live ? tuner.axis.name : "Play your music").font(.system(size: 20, weight: .semibold)).foregroundStyle(color)
                Spacer()
                HStack(spacing: 4) {
                    ForEach(0..<session.queue.count, id: \.self) { i in
                        Capsule().fill(i < session.index ? color : i == session.index ? .white : Color(white: 0.25)).frame(width: 5, height: 14)
                    }
                }
                .accessibilityElement().accessibilityLabel("Pick \(session.index + 1) of \(session.queue.count)")
                IconButton(symbol: "arrow.uturn.backward", label: "Back") { tuner.back() }.padding(.trailing, -6)
            }
            .frame(height: 28).inset()
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 10) {
                option(0)
                Button { tuner.pick(nil) } label: { BoxLabel(title: "Same", color: .white, filled: false).frame(width: 76) }
                    .buttonStyle(Press()).help("Can\u{2019}t hear a difference (\u{2193})")
                option(1)
            }
        }
    }
    private func option(_ s: Int) -> some View {
        let playing = tuner.side == s
        return Button { tuner.pick(s) } label: {
            VStack(spacing: 16) {
                Bars(meter: tuner.meter, color: color, active: playing).frame(height: 62).inset()
                BoxLabel(title: s == 0 ? "\u{2190}" : "\u{2192}", color: color, filled: playing)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .onHover { tuner.hover(s, $0) }
        .animation(.easeOut(duration: 0.18), value: playing)
        .accessibilityLabel(s == 0 ? "Keep left sound" : "Keep right sound").accessibilityValue(playing ? "Playing" : "")
    }
}

// MARK: Home, with a sound

struct ProfileView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    let profile: Profile
    @State private var name = ""
    @FocusState private var naming: Bool
    private var filters: [Filter] { profile.tuning.filters(profile.gains) }
    private var status: String? {
        if tuner.original { return "Without EQ" }
        if engine.hearsNothing { return "Can’t hear your music. Check audio access in System Settings." }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if tuner.renaming {
                    TextField("Name", text: $name).textFieldStyle(.plain).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                        .focused($naming).onSubmit { tuner.rename(name) }.onExitCommand { tuner.renaming = false }
                        .onAppear { name = profile.name; DispatchQueue.main.async { naming = true } }
                } else {
                    Menu {
                        ForEach(tuner.shelf.profiles) { p in Toggle(p.name, isOn: Binding(get: { p.id == profile.id }, set: { _ in tuner.assign(p.id) })) }
                        Toggle("No EQ here", isOn: Binding(get: { false }, set: { _ in tuner.assign(nil) }))
                        Divider()
                        Button("New headphones…") { tuner.find() }
                    } label: {
                        HStack(spacing: 6) { Title(profile.name); Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(quiet) }.contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Sound: \(profile.name)")
                }
                Spacer()
                if !tuner.edits.isEmpty { IconButton(symbol: "arrow.uturn.backward", label: "Undo") { tuner.undoEdit() } }
                AppMenu(tuner: tuner)
            }
            .frame(height: 28).inset()
            Group {
                if let status { Text(status).font(.system(size: 13)).foregroundStyle(quiet).lineLimit(1) }
                else { OutputLine(engine: engine, before: tuner.paused ? "Paused on " : "On ") }
            }
            .padding(.top, 4).inset()
            Spacer(minLength: 0)
            Group {
                Curve(tuning: profile.tuning, filters: tuner.original ? [] : filters, targets: tuner.library.targets(profile.tuning.rig)) { tuner.retarget($0) }.frame(height: 190).inset()
                Spacer(minLength: 0)
                SourceSwitch(tuner: tuner, profile: profile)
                Spacer(minLength: 0)
                HStack(spacing: 22) { ForEach(0..<4, id: \.self) { TickSlider(tuner: tuner, index: $0) } }.inset()
                Spacer(minLength: 0)
                Settings(filters: filters, preamp: 0 - profile.tuning.peak(profile.gains)).inset()
            }
            .opacity(tuner.original ? 0.35 : 1)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                BoxLabel(title: "Hold for original", color: .white, filled: tuner.original)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in tuner.setOriginal(true) }.onEnded { _ in tuner.setOriginal(false) })
                    .accessibilityAddTraits(.isButton).accessibilityAction { tuner.setOriginal(!tuner.original) }
                BoxButton(title: "Done", color: accents[0], filled: true) { tuner.close() }
            }
        }
        .animation(.easeOut(duration: 0.15), value: tuner.original)
    }
}

/// What reaches your ears: your tuned response over the untouched headphone and the target.
struct Curve: View {
    let tuning: Tuning, filters: [Filter], targets: [Target], aim: (String) -> Void
    private let limit = 15.0, labels: CGFloat = 18
    private static func x(_ f: Double) -> Double { log(f / 20) / log(1000) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 16) {
                key("You", .white, StrokeStyle(lineWidth: 3, lineCap: .round), shade: true)
                if tuning.stock != nil {
                    key("Stock", Color(white: 0.5), StrokeStyle(lineWidth: 2, lineCap: .round))
                    Menu { TargetItems(targets: targets, current: tuning.target, action: aim) } label: {
                        HStack(spacing: 5) {
                            key(tuning.target ?? "", .white, Self.dotted)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(quiet)
                        }
                        .contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).help("Change the target").accessibilityLabel("Target: \(tuning.target ?? "")")
                }
            }
            Canvas { ctx, size in
                let plot = size.height - labels, yours = tuning.heard(filters), last = CGFloat(yours.count - 1)
                func y(_ db: Double) -> CGFloat { CGFloat((limit - db) / (2 * limit)) * plot }
                func path(_ v: [Double]) -> Path {
                    var p = Path(), pen = false
                    for (i, db) in v.enumerated() {
                        guard abs(db) < limit else { pen = false; continue }
                        let q = CGPoint(x: CGFloat(i) / last * size.width, y: y(db))
                        if pen { p.addLine(to: q) } else { p.move(to: q); pen = true }
                    }
                    return p
                }
                var zero = Path(); zero.move(to: CGPoint(x: 0, y: y(0))); zero.addLine(to: CGPoint(x: size.width, y: y(0)))
                ctx.stroke(zero, with: .color(Color(white: 0.18)), lineWidth: 1)
                if let stock = tuning.stock { ctx.stroke(path(stock), with: .color(Color(white: 0.5)), style: StrokeStyle(lineWidth: 2, lineJoin: .round)) }
                ctx.stroke(path(yours), with: .linearGradient(Self.gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                if let r = tuning.reference { ctx.stroke(path(r), with: .color(.white), style: Self.dotted) }
                for (f, t, anchor) in [(20.0, "20 Hz", UnitPoint.bottomLeading), (200, "200", .bottom), (2000, "2k", .bottom), (20000, "20k", .bottomTrailing)] {
                    ctx.draw(Text(t).font(.system(size: 11)).foregroundStyle(quiet), at: CGPoint(x: Self.x(f) * size.width, y: size.height), anchor: anchor)
                }
            }
            .accessibilityElement().accessibilityLabel("Your response compared with stock and the target")
        }
    }
    private static let dotted = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 4.5])
    private static let gradient = Gradient(stops: Axis.all.enumerated().map { .init(color: accents[$0], location: x($1.freq)) })
    private func key(_ name: String, _ color: Color, _ style: StrokeStyle, shade: Bool = false) -> some View {
        HStack(spacing: 6) {
            Path { $0.move(to: CGPoint(x: 1, y: 5)); $0.addLine(to: CGPoint(x: 19, y: 5)) }
                .stroke(shade ? AnyShapeStyle(LinearGradient(gradient: Gradient(colors: accents), startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(color), style: style)
                .frame(width: 20, height: 10)
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(quiet)
        }
    }
}

/// Jump between what you picked and the target. Neither is lit once you drag a slider.
struct SourceSwitch: View {
    @ObservedObject var tuner: Tuner
    let profile: Profile
    private static let gap: CGFloat = 3
    var body: some View {
        HStack(spacing: Self.gap) {
            segment("My picks", profile.picks)
            segment(profile.tuning.target ?? "No change", profile.tuning.centers)
        }
        .padding(Self.gap).background(Color(white: 0.11), in: Shape.rect(Shape.box))
    }
    private func segment(_ title: String, _ gains: [Double]) -> some View {
        let on = tuner.isUsing(gains)
        return Button { tuner.use(gains) } label: {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? .black : .white)
                .frame(maxWidth: .infinity).frame(height: 28).background(on ? .white : .clear, in: Shape.rect(Shape.inside(Shape.box, Self.gap))).contentShape(Rectangle())
        }
        .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The exact numbers, the same ones the export writes.
struct Settings: View {
    let filters: [Filter], preamp: Double

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(filters.indices, id: \.self) { i in
                let f = filters[i]
                row(f.kind == .peak ? "Peak" : "Low shelf", String(format: "%.0f Hz", f.freq), String(format: "%+.1f dB", f.gain), String(format: "Q %.2f", f.q),
                    i < accents.count ? accents[i] : quiet)
            }
            row("Preamp", "", String(format: "%+.1f dB", preamp), "", .white)
        }
        .font(.system(size: 12, weight: .medium)).monospacedDigit()
    }
    private func row(_ kind: String, _ freq: String, _ gain: String, _ q: String, _ color: Color) -> some View {
        GridRow {
            Text(kind).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
            Text(freq).frame(width: 74, alignment: .trailing)
            Text(gain).frame(width: 74, alignment: .trailing)
            Text(q).foregroundStyle(quiet).frame(width: 60, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }
}

/// Drag anywhere across the ticks; the sound follows live.
struct TickSlider: View {
    @ObservedObject var tuner: Tuner
    let index: Int
    @State private var dragging = false
    private let ticks = 11
    private var axis: Axis { Axis.all[index] }
    private var range: ClosedRange<Double> { tuner.profile?.tuning.range(index) ?? 0...1 }
    private var value: Double { tuner.profile?.gains[index] ?? 0 }
    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(0..<ticks, id: \.self) { i in
                        Capsule().fill(accents[index].opacity(Double(i) <= fraction * Double(ticks - 1) + 0.01 ? 1 : 0.24)).frame(width: 4)
                        if i < ticks - 1 { Spacer(minLength: 0) }
                    }
                }
                .contentShape(Rectangle().inset(by: -8))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { if !dragging { dragging = true; tuner.beginEdit() }; set(Double($0.location.x / g.size.width)) }
                    .onEnded { _ in dragging = false; tuner.save() })
            }
            .frame(height: 34)
            Text(axis.name).font(.system(size: 13, weight: .medium)).foregroundStyle(accents[index])
        }
        .accessibilityElement().accessibilityLabel(axis.name).accessibilityValue("\(Int((fraction * 100).rounded())) percent")
        .accessibilityAdjustableAction { tuner.beginEdit(); set(fraction + ($0 == .increment ? 0.1 : -0.1)); tuner.save() }
    }
    private func set(_ f: Double) { tuner.adjust(index, to: range.lowerBound + min(1, max(0, f)) * (range.upperBound - range.lowerBound)) }
}

// MARK: Menus

/// Everything that is not about sound, kept out of the way.
struct AppMenu: View {
    var tuner: Tuner?
    var body: some View {
        Menu {
            if let tuner, tuner.profile != nil {
                Button("Tune again by ear") { tuner.tuneAgain() }
                Button("Rename") { tuner.renaming = true }
                Button("Export EQ files…") { tuner.export() }
                Button("Delete", role: .destructive) {
                    let a = NSAlert(); a.messageText = "Delete “\(tuner.profile?.name ?? "")”?"; a.informativeText = "This can’t be undone."
                    a.addButton(withTitle: "Delete").hasDestructiveAction = true; a.addButton(withTitle: "Cancel")
                    if a.runModal() == .alertFirstButtonReturn { tuner.remove() }
                }
                Divider()
                Toggle("Pause EQ", isOn: Binding(get: { tuner.paused }, set: { tuner.paused = $0 }))
            }
            Toggle("Open at Login", isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { on in
                do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { NSAlert(error: error).runModal() }
            }))
            Divider()
            Button("Quit Earshot") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundStyle(quiet).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).padding(.trailing, -6).accessibilityLabel("More")
    }
}

struct BoxMenu<Items: View>: View {
    let title: String
    @ViewBuilder let items: Items
    var body: some View {
        Menu { items } label: { BoxLabel(title: title, color: .white, filled: false) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }
}
/// Names the output wherever it matters, and changes it on the spot. This is the Mac's own output setting, because that is what Earshot plays through.
struct OutputLine: View {
    @ObservedObject var engine: AudioEngine
    let before: String
    var body: some View {
        Menu {
            ForEach(engine.devices) { d in Toggle(d.name, isOn: Binding(get: { d.uid == engine.device?.uid }, set: { _ in engine.select(d) })) }
        } label: {
            HStack(spacing: 5) {
                (Text(before).foregroundStyle(quiet) + Text(engine.device?.name ?? "no output").foregroundStyle(.white)).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(quiet)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).help("Change the Mac’s sound output").accessibilityLabel("Output: \(engine.device?.name ?? "none")")
    }
}
struct OutputMenu: View {
    @ObservedObject var engine: AudioEngine
    let title: String
    var body: some View { BoxMenu(title: title) { ForEach(engine.devices.filter { !$0.isSpeaker }) { d in Button(d.name) { engine.select(d) } } }.accessibilityLabel("Output: \(title)") }
}

// MARK: Parts

struct Bars: View {
    @ObservedObject var meter: Meter
    let color: Color, active: Bool
    var copies = 1

    var body: some View {
        Canvas { ctx, size in
            let n = Meter.bars * copies, w: CGFloat = 5, gap = (size.width - w * CGFloat(n)) / CGFloat(n - 1)
            for i in 0..<n {
                let level = active ? meter.levels[i % Meter.bars == i ? i : n - 1 - i] : 0
                let h = max(w, level * size.height)
                ctx.fill(Path(roundedRect: CGRect(x: CGFloat(i) * (w + gap), y: (size.height - h) / 2, width: w, height: h), cornerRadius: w / 2), with: .color(color.opacity(active ? 1 : 0.35)))
            }
        }
        .accessibilityHidden(true)
    }
}

struct BoxLabel: View {
    let title: String, color: Color, filled: Bool
    var body: some View {
        Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.tail)
            .foregroundStyle(filled ? .black : color)
            .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 38)
            .background(filled ? color : color.opacity(0.17), in: Shape.rect(Shape.box))
    }
}
struct BoxButton: View {
    let title: String, color: Color, filled: Bool, action: () -> Void
    var body: some View { Button(action: action) { BoxLabel(title: title, color: color, filled: filled) }.buttonStyle(Press()) }
}
struct IconButton: View {
    let symbol: String, label: String, action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(quiet).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(Press()).help(label).accessibilityLabel(label)
    }
}
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
