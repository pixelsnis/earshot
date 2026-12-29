import SwiftUI

struct ProfileView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    let profile: Profile
    @State private var name = ""
    @FocusState private var naming: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    private var sound: Sound { profile.playing }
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
                    .menuStyle(.button).buttonStyle(Press(glow: .text)).menuIndicator(.hidden).accessibilityLabel("Sound: \(profile.name)")
                }
                Spacer()
                HStack { if !tuner.edits.isEmpty { IconButton(symbol: "arrow.uturn.backward", label: "Undo") { tuner.undoEdit() }.transition(.opacity) } }
                    .animation(Motion.fade, value: tuner.edits.isEmpty)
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
                Curve(profile: profile, original: tuner.original || tuner.fresh).animation(still ? nil : Motion.fade, value: tuner.original).frame(height: 190).inset()
                Spacer(minLength: 0)
                SourceSwitch(tuner: tuner, profile: profile)
                Spacer(minLength: 0)
                HStack(spacing: 22) { ForEach(0..<4, id: \.self) { TickSlider(tuner: tuner, index: $0) } }.inset()
                Spacer(minLength: 0)
                Settings(filters: sound.filters, preamp: sound.preamp).frame(height: 21 * CGFloat(Settings.rows(profile)) - 6, alignment: .top)
                    .transaction { $0.animation = nil }.geometryGroup().inset()       // numbers are there to be read, so they just change
            }
            .opacity(tuner.original ? 0.35 : 1)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                BoxLabel(title: "Hold for original", color: .white, filled: tuner.original)
                    .modifier(Glow(kind: .box)).scaleEffect(tuner.original && !still ? 0.97 : 1)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in tuner.setOriginal(true) }.onEnded { _ in tuner.setOriginal(false) })
                    .accessibilityAddTraits(.isButton).accessibilityAction { tuner.setOriginal(!tuner.original) }
                BoxButton(title: "Done", color: accents[0], filled: true) { tuner.close() }
            }
        }
        .animation(Motion.fade, value: tuner.original)
        .onAppear { if tuner.fresh { withAnimation(still ? nil : Motion.reveal.delay(0.15)) { tuner.revealed() } } }
    }
}
