import SwiftUI

/// The one control for what you hear. Moving bars mean "playing", exactly as they do while picking.
struct SourceSwitch: View {
    @ObservedObject var tuner: Tuner
    let profile: Profile
    @Environment(\.accessibilityReduceMotion) private var still
    private static let gap: CGFloat = 3
    private var targets: [Target] { tuner.library.targets(profile.target.rig) }

    var body: some View {
        HStack(spacing: Self.gap) {
            segment(profile.edited ? "My picks, edited" : "My picks", on: !profile.onTarget) { tuner.hearMine() }
                .help(profile.edited && !profile.onTarget ? "Press to drop your slider changes" : "Hear your own sound")
            segment(profile.target.target ?? "No EQ", on: profile.onTarget) { tuner.hearTarget() }
                .help("Hear the target")
                .overlay(alignment: .trailing) {
                    if targets.count > 1 {
                        Menu { TargetItems(targets: targets, current: profile.target.target) { tuner.hearTarget($0) } } label: {
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(profile.onTarget ? .black : quiet).frame(width: 34, height: 28).contentShape(Rectangle())
                        }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).help("Hear another target").accessibilityLabel("Other targets")
                    }
                }
        }
        .background { thumb }
        .padding(Self.gap).background(Color(white: 0.11), in: Shape.rect(Shape.box))
        .animation(still ? Motion.fade : .smooth(duration: 0.25), value: profile.onTarget)
    }
    /// One light that moves to what is playing.
    private var thumb: some View {
        GeometryReader { g in
            let w = (g.size.width - Self.gap) / 2
            Shape.rect(Shape.inside(Shape.box, Self.gap)).fill(.white).frame(width: w)
                .offset(x: profile.onTarget ? w + Self.gap : 0)
                .id(still ? profile.onTarget : false)       // with less motion it fades from one place to the other
        }
    }
    private func segment(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).contentTransition(.identity)
                .overlay(alignment: .leading) { if on { PlayingBars(meter: tuner.meter).offset(x: -23).transition(.opacity) } }     // beside the name, which stays where it is
            .foregroundStyle(on ? .black : .white)
            .frame(maxWidth: .infinity).frame(height: 28).contentShape(Rectangle())
        }
        .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : []).accessibilityValue(on ? "Playing" : "")
    }
}

/// Four small bars that move with the music.
struct PlayingBars: View {
    let meter: Meter
    var body: some View {
        Live(meter: meter) { levels in
            HStack(spacing: 2) { ForEach([1, 5, 9, 12], id: \.self) { i in Capsule().frame(width: 2.5, height: 3 + 10 * levels[i]) } }
        }
        .frame(width: 16, height: 13).accessibilityHidden(true)
    }
}
