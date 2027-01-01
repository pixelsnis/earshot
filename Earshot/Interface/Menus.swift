import AppKit
import ServiceManagement
import SwiftUI

/// Everything that is not about sound, kept out of the way.
struct AppMenu: View {
    var tuner: Tuner?
    @ObservedObject var updater = Updater.shared
    var body: some View {
        Menu {
            if let r = updater.available {
                Button(updater.installing ? "Updating…" : "Update to Earshot \(r.version)") { updater.install() }.disabled(updater.installing)
                Divider()
            }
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
            Button("Check for Updates…") { updater.check() }.disabled(updater.checking || updater.installing)
            Toggle("Check Automatically", isOn: $updater.automatic)
            Divider()
            Button("Quit Earshot") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundStyle(quiet).frame(width: 28, height: 28).contentShape(Rectangle())
                .overlay(alignment: .topTrailing) { if updater.available != nil { Circle().fill(accents[0]).frame(width: 6, height: 6).padding(5) } }   // an update is waiting
        }
        .menuStyle(.button).buttonStyle(Press(glow: .icon)).menuIndicator(.hidden).padding(.trailing, -6).accessibilityLabel(updater.available == nil ? "More" : "More, update available")
    }
}

struct BoxMenu<Items: View>: View {
    let title: String
    @ViewBuilder let items: Items
    var body: some View {
        Menu { items } label: { BoxLabel(title: title, color: .white, filled: false) }
            .menuStyle(.button).buttonStyle(Press(glow: .box)).menuIndicator(.hidden)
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
        .menuStyle(.button).buttonStyle(Press(glow: .text)).menuIndicator(.hidden).help("Change the Mac’s sound output").accessibilityLabel("Output: \(engine.device?.name ?? "none")")
    }
}

struct OutputMenu: View {
    @ObservedObject var engine: AudioEngine
    let title: String
    var body: some View { BoxMenu(title: title) { ForEach(engine.devices.filter { !$0.isSpeaker }) { d in Button(d.name) { engine.select(d) } } }.accessibilityLabel("Output: \(title)") }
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
