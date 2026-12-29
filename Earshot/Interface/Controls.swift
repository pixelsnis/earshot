import SwiftUI

/// Draws again for every frame while the music moves the bars, and not at all in silence.
struct Live<Content: View>: View {
    @ObservedObject var meter: Meter
    @ViewBuilder let content: ([CGFloat]) -> Content
    var body: some View { TimelineView(.animation(minimumInterval: 1 / 60, paused: !meter.moving)) { content(meter.levels(at: $0.date)) } }
}

struct Bars: View {
    let meter: Meter
    let color: Color, active: Bool
    var copies = 1

    var body: some View { Drawing(meter: meter, color: color, copies: copies, on: active ? 1 : 0).accessibilityHidden(true) }

    /// on: 0 is a row of dots, 1 follows the music.
    private struct Drawing: View, Animatable {
        let meter: Meter, color: Color, copies: Int
        var on: CGFloat
        var animatableData: CGFloat { get { on } set { on = newValue } }
        var body: some View {
            Live(meter: meter) { levels in
                Canvas { ctx, size in
                    let n = Meter.bars * copies, w: CGFloat = 5, gap = (size.width - w * CGFloat(n)) / CGFloat(n - 1)
                    for i in 0..<n {
                        let h = max(w, on * levels[i % Meter.bars == i ? i : n - 1 - i] * size.height)
                        ctx.fill(Path(roundedRect: CGRect(x: CGFloat(i) * (w + gap), y: (size.height - h) / 2, width: w, height: h), cornerRadius: w / 2), with: .color(color.opacity(0.35 + 0.65 * on)))
                    }
                }
            }
        }
    }
}

struct BoxLabel: View {
    let title: String
    var symbol: String?
    let color: Color, filled: Bool
    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
            Text(title).contentTransition(.opacity)
        }
        .font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.tail)
            .foregroundStyle(filled ? .black : color)
            .padding(.horizontal, 14).frame(maxWidth: .infinity).frame(height: 38)
            .background(filled ? color : color.opacity(0.17), in: Shape.rect(Shape.box))
    }
}

struct BoxButton: View {
    let title: String
    var symbol: String?
    let color: Color, filled: Bool, action: () -> Void
    var body: some View { Button(action: action) { BoxLabel(title: title, symbol: symbol, color: color, filled: filled) }.buttonStyle(Press(glow: .box)) }
}

struct IconButton: View {
    let symbol: String, label: String, action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(quiet).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(Press(glow: .icon)).help(label).accessibilityLabel(label)
    }
}

/// Gives way under a press and lights up under the pointer.
struct Press: ButtonStyle {
    var glow = Glow.Kind.none
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(Glow(kind: glow))
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1).opacity(configuration.isPressed && still ? 0.7 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// The pointer's highlight: there at once, gone softly.
struct Glow: ViewModifier {
    enum Kind { case none, box, icon, text }
    let kind: Kind
    @State private var over = false
    func body(content: Content) -> some View {
        content
            .background { if kind == .icon || kind == .text { light(0.12, Shape.rect(7)).padding(.horizontal, kind == .text ? -6 : 0).padding(.vertical, kind == .text ? -3 : 0) } }
            .overlay { if kind == .box { light(0.09, Shape.rect(Shape.box)) } }
            .onHover { over = $0 }
    }
    private func light(_ strength: Double, _ shape: RoundedRectangle) -> some View {
        shape.fill(.white.opacity(over ? strength : 0)).animation(over ? nil : Motion.fade, value: over).allowsHitTesting(false)
    }
}
