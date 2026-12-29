import SwiftUI

/// The one control for what you hear. Moving bars mean "playing", exactly as they do while picking.
struct SourceSwitch: View {
    @ObservedObject var tuner: Tuner
    let profile: Profile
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
        .padding(Self.gap).background(Color(white: 0.11), in: Shape.rect(Shape.box))
        .animation(.easeOut(duration: 0.18), value: profile.onTarget)
    }
    private func segment(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if on { PlayingBars(meter: tuner.meter).transition(.opacity) }
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(on ? .black : .white)
            .frame(maxWidth: .infinity).frame(height: 28).background(on ? .white : .clear, in: Shape.rect(Shape.inside(Shape.box, Self.gap))).contentShape(Rectangle())
        }
        .buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : []).accessibilityValue(on ? "Playing" : "")
    }
}

/// Four small bars that move with the music.
struct PlayingBars: View {
    @ObservedObject var meter: Meter
    var body: some View {
        HStack(spacing: 2) {
            ForEach([1, 5, 9, 12], id: \.self) { i in Capsule().frame(width: 2.5, height: 3 + 10 * meter.levels[i]) }
        }
        .frame(height: 13).accessibilityHidden(true)
    }
}
