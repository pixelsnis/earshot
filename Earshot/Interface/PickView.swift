import SwiftUI

/// The screen stays while the answers move it along: both sides push out to the left, the bar fills, and the next two push in from the right.
struct PickView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    let session: Session
    @Environment(\.accessibilityReduceMotion) private var still
    private var color: Color { accents[session.axis] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack(alignment: .leading) {
                    Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(color).lineLimit(1).fixedSize()
                        .id(title).transition(push(24))
                }
                Spacer()
                Progress(fill: session.fill, current: session.axis)
                IconButton(symbol: "arrow.uturn.backward", label: "Back") { tuner.back() }.padding(.trailing, -6)
            }
            .frame(height: 28).inset()
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 10) {
                option(0)
                Button { tuner.pick(nil) } label: { BoxLabel(title: "Either", color: .white, filled: false).frame(width: 76) }
                    .buttonStyle(Press(glow: .box)).help("Both are fine (\u{2193})")
                option(1)
            }
            .overlay(alignment: .topLeading) { cursor }
        }
        .animation(still ? Motion.fade : .smooth(duration: 0.3), value: title)
        .animation(still ? Motion.fade : .smooth(duration: 0.3), value: session.index)
    }
    private var title: String { engine.hearing ? tuner.axis.name : "Play your music" }

    /// Answers push the old pick out to the left and the next one in from the right. Going back runs the other way.
    private struct Push: Transition {
        let tuner: Tuner, distance: CGFloat, still: Bool
        func body(content: Content, phase: TransitionPhase) -> some View {
            // phase.value is -1 before it arrives and 1 once it has left
            content.offset(x: still ? 0 : -distance * phase.value * (tuner.forward ? 1 : -1)).opacity(phase.isIdentity ? 1 : 0)
        }
    }
    /// The old one is mostly gone before the next arrives, so they are never read over each other.
    private func push(_ distance: CGFloat) -> some Transition {
        let push = Push(tuner: tuner, distance: distance, still: still)
        return AsymmetricTransition(insertion: push.animation(.smooth(duration: 0.36).delay(0.1)), removal: push.animation(.smooth(duration: 0.24)))
    }

    /// One bar for each part of the sound, in its colour. How many picks a part takes depends on the answers, so there is nothing to count.
    private struct Progress: View {
        let fill: [Double], current: Int
        @Environment(\.accessibilityReduceMotion) private var still
        var body: some View {
            HStack(spacing: 4) {
                ForEach(fill.indices, id: \.self) { i in
                    let w: CGFloat = i == current ? 60 : 20      // the wide one is where you are
                    Capsule().fill(accents[i].opacity(i == current ? 0.35 : 0.2)).frame(width: w, height: 6)
                        .overlay(alignment: .leading) { Rectangle().fill(accents[i]).frame(width: w * fill[i]) }
                        .clipShape(Capsule())
                }
            }
            .animation(still ? nil : .smooth(duration: 0.45), value: fill)
            .accessibilityElement().accessibilityLabel("Part \(current + 1) of \(fill.count)").accessibilityValue("\(Int((fill[current] * 100).rounded())) percent")
        }
    }
    /// Shows how to compare, by doing it.
    private var cursor: some View {
        GeometryReader { g in
            let side = (g.size.width - 76 - 20) / 4      // centre of the left option
            ZStack {
                if let h = tuner.hint {
                    Pointer().fill(color).stroke(.white, style: StrokeStyle(lineWidth: 2, lineJoin: .round)).frame(width: 17, height: 27)
                        .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                        .offset(x: h == .left ? side : h == .right ? g.size.width - side : g.size.width / 2, y: 31)     // the tip is what points
                        .transition(.opacity)
                }
            }
            .animation(still && tuner.hint != nil ? nil : Motion.glide, value: tuner.hint)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func option(_ s: Int) -> some View {
        let playing = tuner.side == s
        return Button { tuner.pick(s) } label: {
            VStack(spacing: 16) {
                ZStack {
                    Bars(meter: tuner.meter, color: color, active: playing).id(session.index).transition(push(44))
                }
                .frame(height: 62).inset()
                BoxLabel(title: s == 0 ? "\u{2190}" : "\u{2192}", color: color, filled: playing)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .onContinuousHover { if case .active = $0 { tuner.hover(s, true) } else { tuner.hover(s, false) } }
        .animation(Motion.quick, value: playing)
        .accessibilityLabel(s == 0 ? "Keep left sound" : "Keep right sound").accessibilityValue(playing ? "Playing" : "")
    }
}

/// The Mac's arrow, larger and in the colour of the part, so nobody takes it for their own.
private struct Pointer: SwiftUI.Shape {
    func path(in r: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(0, 0), (0, 17), (3.9, 13.4), (6.4, 19.2), (9, 18.1), (6.5, 12.3), (12, 12.3)]
        return Path { p in p.addLines(points.map { CGPoint(x: r.minX + $0.0 / 12 * r.width, y: r.minY + $0.1 / 19.2 * r.height) }); p.closeSubpath() }
    }
}
