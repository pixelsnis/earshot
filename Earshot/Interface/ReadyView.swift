import AppKit
import SwiftUI

struct ReadyView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine

    private enum State { case speakers, blocked, waiting, ready }
    private var state: State {
        if engine.device?.isSpeaker ?? true { return .speakers }
        if engine.hearing { return .ready }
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
                if state == .waiting, tuner.shelf.profiles.isEmpty { Text("macOS will ask to share audio. Nothing is recorded or sent.") }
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
                    BoxButton(title: state == .ready ? "Start" : "Play", symbol: state == .ready ? nil : "play.fill", color: accents[0], filled: state == .ready) { tuner.go() }
                    if !targets.isEmpty {
                        BoxMenu(title: "Target: \(tuner.draft?.target ?? "")") { TargetItems(targets: targets, current: tuner.draft?.target) { tuner.aim($0) } }
                    }
                }
            }
        }
        .animation(Motion.quick, value: state)
    }
}
