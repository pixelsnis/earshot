import SwiftUI

struct PickView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    let session: Session
    @Environment(\.accessibilityReduceMotion) private var still
    private var color: Color { accents[session.axis] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(engine.hearing ? tuner.axis.name : "Play your music").font(.system(size: 20, weight: .semibold)).foregroundStyle(color)
                Spacer()
                Progress(fill: session.fill, current: session.axis)
                IconButton(symbol: "arrow.uturn.backward", label: "Back") { tuner.back() }.padding(.trailing, -6)
            }
            .frame(height: 28).inset()
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 10) {
                option(0)
                Button { tuner.pick(nil) } label: { BoxLabel(title: "Either", color: .white, filled: false).frame(width: 76) }
                    .buttonStyle(Press()).help("Both are fine (\u{2193})")
                option(1)
            }
            .overlay(alignment: .topLeading) { cursor }
        }
    }
    /// One bar for each part of the sound, in its colour. How many picks a part takes depends on the answers, so there is nothing to count.
    private struct Progress: View {
        let fill: [Double], current: Int
        var body: some View {
            HStack(spacing: 4) {
                ForEach(fill.indices, id: \.self) { i in
                    Capsule().fill(accents[i].opacity(i == current ? 0.4 : 0.2)).frame(width: 30, height: 6)
                        .overlay(alignment: .leading) { Rectangle().fill(accents[i]).frame(width: 30 * fill[i]) }
                        .clipShape(Capsule())
                }
            }
            .accessibilityElement().accessibilityLabel("Part \(current + 1) of \(fill.count)").accessibilityValue("\(Int((fill[current] * 100).rounded())) percent")
        }
    }
    /// Shows how to compare, by doing it.
    private var cursor: some View {
        GeometryReader { g in
            let side = (g.size.width - 76 - 20) / 4      // centre of the left option
            ZStack {
                if let h = tuner.hint {
                    Circle().fill(.white.opacity(0.75)).frame(width: 20, height: 20)
                        .position(x: h == .left ? side : h == .right ? g.size.width - side : g.size.width / 2, y: 31)
                        .transition(.opacity)
                }
            }
            .animation(still && tuner.hint != nil ? nil : .smooth(duration: 0.4), value: tuner.hint)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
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
        .onContinuousHover { if case .active = $0 { tuner.hover(s, true) } else { tuner.hover(s, false) } }
        .animation(.easeOut(duration: 0.18), value: playing)
        .accessibilityLabel(s == 0 ? "Keep left sound" : "Keep right sound").accessibilityValue(playing ? "Playing" : "")
    }
}
