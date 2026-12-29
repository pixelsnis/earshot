import AppKit
import SwiftUI

/// Shown while eqMac is running, because two EQs would fight.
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
        .animation(Motion.quick, value: speaker)
    }
}
