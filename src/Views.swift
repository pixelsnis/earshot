import SwiftUI

private let accents: [Color] = [
    Color(red: 1.00, green: 0.48, blue: 0.20), // bass
    Color(red: 0.96, green: 0.40, blue: 0.72), // warmth
    Color(red: 0.42, green: 0.90, blue: 0.96), // vocals
    Color(red: 1.00, green: 0.90, blue: 0.32), // treble
]
private let quiet = Color(white: 0.62)

struct RootView: View {
    static func size(_ s: Tuner.Screen) -> CGSize { CGSize(width: 440, height: s == .done ? 612 : 212) }
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            switch tuner.screen {
            case .start: StartView(tuner: tuner, engine: engine).transition(swap)
            case .pick: PickView(tuner: tuner, engine: engine).id(tuner.session.index).transition(swap)
            case .done: DoneView(tuner: tuner, engine: engine).transition(swap)
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 22)
        .frame(width: Self.size(tuner.screen).width, height: Self.size(tuner.screen).height)
        .background(RoundedRectangle(cornerRadius: 42, style: .continuous).fill(.black).gesture(WindowDragGesture()))
        .animation(still ? nil : .smooth(duration: 0.28), value: tuner.screen)
        .animation(still ? nil : .smooth(duration: 0.28), value: tuner.session.index)
        .environment(\.colorScheme, .dark)
        .frame(maxHeight: .infinity, alignment: .top)
    }
    private var swap: AnyTransition { still ? .opacity : AnyTransition(.blurReplace) }
}

// MARK: Start

struct StartView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine

    private enum State { case eqMac, speakers, blocked, waiting, ready }
    private var state: State {
        if engine.eqMacRunning { return .eqMac }
        if engine.device?.isSpeaker ?? true { return .speakers }
        if engine.phase == .live { return .ready }
        return engine.hearsNothing ? .blocked : .waiting
    }
    private var title: String {
        switch state {
        case .eqMac: "Quit eqMac first"
        case .speakers: "Where are your HD 6XX?"
        case .blocked: "Can\u{2019}t hear your music"
        case .waiting: "Play a song you know well"
        case .ready: "Pick the side you like"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                if tuner.profile != nil { IconButton(symbol: "xmark", label: "Keep current sound") { tuner.cancelRedo() } }
            }
            .frame(height: 28)
            Spacer(minLength: 0)
            Bars(meter: tuner.meter, color: accents[0], active: true, copies: 2).frame(height: 62)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                switch state {
                case .eqMac:
                    PillButton(title: "Quit eqMac", color: accents[0], filled: true) {
                        NSRunningApplication.runningApplications(withBundleIdentifier: "com.bitgapp.eqmac").forEach { $0.terminate() }
                    }
                case .speakers:
                    if let s = engine.suggestion { PillButton(title: s.name, color: accents[0], filled: true) { engine.select(s) } }
                    outputMenu(engine.suggestion == nil ? "Choose output" : "Other")
                case .blocked:
                    PillButton(title: "Allow audio access", color: accents[0], filled: true) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
                    }
                case .waiting, .ready:
                    PillButton(title: "Start", color: accents[0], filled: state == .ready) { tuner.start() }.disabled(state != .ready)
                    outputMenu(engine.device?.name ?? "Output")
                }
            }
        }
    }
    private func outputMenu(_ title: String) -> some View {
        Menu { ForEach(engine.devices) { d in Button(d.name) { engine.select(d) } } } label: { PillLabel(title: title, color: .white, filled: false) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Output: \(title)")
    }
}

// MARK: Pick

struct PickView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    private var color: Color { accents[tuner.session.round.axis] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(engine.phase == .live ? tuner.axis.name : "Play your music").font(.system(size: 20, weight: .semibold)).foregroundStyle(color)
                Spacer()
                HStack(spacing: 4) {
                    ForEach(0..<tuner.session.queue.count, id: \.self) { i in
                        Capsule().fill(i < tuner.session.index ? color : i == tuner.session.index ? .white : Color(white: 0.25)).frame(width: 5, height: 14)
                    }
                }
                .accessibilityElement().accessibilityLabel("Pick \(tuner.session.index + 1) of \(tuner.session.queue.count)")
                IconButton(symbol: "arrow.uturn.backward", label: "Undo") { tuner.undo() }.padding(.trailing, -6)
            }
            .frame(height: 28)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 10) {
                option(0)
                Button { tuner.pick(nil) } label: { PillLabel(title: "Same", color: .white, filled: false).frame(width: 76) }
                    .buttonStyle(Press()).help("Can\u{2019}t hear a difference (\u{2193})")
                option(1)
            }
        }
    }
    private func option(_ s: Int) -> some View {
        let playing = tuner.side == s
        return Button { tuner.pick(s) } label: {
            VStack(spacing: 16) {
                Bars(meter: tuner.meter, color: color, active: playing).frame(height: 62)
                PillLabel(title: s == 0 ? "\u{2190}" : "\u{2192}", color: color, filled: playing)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .onHover { tuner.hover(s, $0) }
        .animation(.easeOut(duration: 0.18), value: playing)
        .accessibilityLabel(s == 0 ? "Keep left sound" : "Keep right sound").accessibilityValue(playing ? "Playing" : "")
    }
}

// MARK: Done

struct DoneView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    private var gains: [Double] { tuner.profile?.gains ?? HD6XX.centers }
    private var filters: [Filter] { HD6XX.filters(gains) }
    private var elsewhere: Bool { engine.device?.uid != tuner.profile?.deviceUID }
    private var status: String {
        if tuner.original { return "Original" }
        if engine.eqMacRunning { return "Off while eqMac is open" }
        if elsewhere { return "Waiting for \(tuner.profile?.deviceName ?? "headphones")" }
        if engine.hearsNothing { return "Can\u{2019}t hear your music" }
        return tuner.paused ? "Paused" : "Your sound"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(status).font(.system(size: 20, weight: .semibold)).foregroundStyle(tuner.original ? quiet : .white)
                    .contentTransition(.opacity).lineLimit(1)
                Spacer()
                if !tuner.edits.isEmpty { IconButton(symbol: "arrow.uturn.backward", label: "Undo") { tuner.undoEdit() } }
                IconButton(symbol: "ear", label: "Tune again by ear") { tuner.redo() }
                IconButton(symbol: "square.and.arrow.up", label: "Export EQ files") { tuner.export() }.padding(.trailing, -6)
            }
            .frame(height: 28)
            Spacer(minLength: 0)
            Group {
                Curve(filters: tuner.original ? [] : filters).frame(height: 190)
                Spacer(minLength: 0)
                SourceSwitch(tuner: tuner)
                Spacer(minLength: 0)
                HStack(spacing: 22) { ForEach(0..<4, id: \.self) { TickSlider(tuner: tuner, index: $0) } }
                Spacer(minLength: 0)
                Settings(filters: filters, preamp: -HD6XX.peak(gains))
            }
            .opacity(tuner.original ? 0.35 : 1)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                PillLabel(title: "Hold for original", color: .white, filled: tuner.original)
                    .contentShape(Capsule())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in tuner.setOriginal(true) }.onEnded { _ in tuner.setOriginal(false) })
                    .accessibilityAddTraits(.isButton).accessibilityAction { tuner.setOriginal(!tuner.original) }
                PillButton(title: "Done", color: accents[0], filled: true) { NSApp.keyWindow?.orderOut(nil); tuner.visible = false }
            }
        }
        .animation(.easeOut(duration: 0.15), value: tuner.original)
    }
}

/// What reaches your ears: your tuned response over the stock HD 6XX and the Harman target.
struct Curve: View {
    let filters: [Filter]
    private let limit = 13.0, labels: CGFloat = 18
    private static func x(_ f: Double) -> Double { log(f / 20) / log(1000) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 16) {
                key("You", .white, StrokeStyle(lineWidth: 3, lineCap: .round), shade: true)
                key("Stock", Color(white: 0.5), StrokeStyle(lineWidth: 2, lineCap: .round))
                key("Harman", .white, Self.dotted)
            }
            Canvas { ctx, size in
                let plot = size.height - labels, yours = Reference.response(with: filters), last = CGFloat(yours.count - 1)
                func y(_ db: Double) -> CGFloat { CGFloat((limit - db) / (2 * limit)) * plot }
                func path(_ v: [Double]) -> Path {
                    var p = Path()
                    for (i, db) in v.enumerated() where db > -limit {
                        let q = CGPoint(x: CGFloat(i) / last * size.width, y: y(db))
                        if p.isEmpty { p.move(to: q) } else { p.addLine(to: q) }
                    }
                    return p
                }
                var zero = Path(); zero.move(to: CGPoint(x: 0, y: y(0))); zero.addLine(to: CGPoint(x: size.width, y: y(0)))
                ctx.stroke(zero, with: .color(Color(white: 0.18)), lineWidth: 1)
                ctx.stroke(path(Reference.stock), with: .color(Color(white: 0.5)), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                ctx.stroke(path(yours), with: .linearGradient(Self.gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                ctx.stroke(path(Reference.harman), with: .color(.white), style: Self.dotted)
                for (f, t, anchor) in [(20.0, "20 Hz", UnitPoint.bottomLeading), (200, "200", .bottom), (2000, "2k", .bottom), (20000, "20k", .bottomTrailing)] {
                    ctx.draw(Text(t).font(.system(size: 11)).foregroundStyle(quiet), at: CGPoint(x: Self.x(f) * size.width, y: size.height), anchor: anchor)
                }
            }
        }
        .accessibilityElement().accessibilityLabel("Your response compared with stock and the Harman target")
    }
    private static let dotted = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 4.5])
    private static let gradient = Gradient(stops: HD6XX.axes.enumerated().map { .init(color: accents[$0], location: x($1.freq)) })
    private func key(_ name: String, _ color: Color, _ style: StrokeStyle, shade: Bool = false) -> some View {
        HStack(spacing: 6) {
            Path { $0.move(to: CGPoint(x: 1, y: 5)); $0.addLine(to: CGPoint(x: 19, y: 5)) }
                .stroke(shade ? AnyShapeStyle(LinearGradient(gradient: Gradient(colors: accents), startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(color), style: style)
                .frame(width: 20, height: 10)
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(quiet)
        }
    }
}

/// Jump between what you picked and the reference. Neither is lit once you drag a slider.
struct SourceSwitch: View {
    @ObservedObject var tuner: Tuner
    var body: some View {
        HStack(spacing: 4) {
            segment("My picks", tuner.profile?.picks ?? HD6XX.centers)
            segment("Harman", HD6XX.centers)
        }
        .padding(4).background(Color(white: 0.11), in: Capsule())
    }
    private func segment(_ title: String, _ gains: [Double]) -> some View {
        let on = tuner.isUsing(gains)
        return Button { tuner.use(gains) } label: {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? .black : .white)
                .frame(maxWidth: .infinity).frame(height: 28).background(on ? .white : .clear, in: Capsule()).contentShape(Capsule())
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
    private var axis: Axis { HD6XX.axes[index] }
    private var value: Double { tuner.profile?.gains[index] ?? axis.center }
    private var fraction: Double { (value - axis.range.lowerBound) / (axis.range.upperBound - axis.range.lowerBound) }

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
    private func set(_ f: Double) { tuner.adjust(index, to: axis.range.lowerBound + min(1, max(0, f)) * (axis.range.upperBound - axis.range.lowerBound)) }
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

struct PillLabel: View {
    let title: String, color: Color, filled: Bool
    var body: some View {
        Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.tail)
            .foregroundStyle(filled ? .black : color)
            .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 38)
            .background(filled ? color : color.opacity(0.17), in: Capsule())
    }
}
struct PillButton: View {
    let title: String, color: Color, filled: Bool, action: () -> Void
    var body: some View { Button(action: action) { PillLabel(title: title, color: color, filled: filled) }.buttonStyle(Press()) }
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
