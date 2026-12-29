import SwiftUI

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

struct BoxLabel: View {
    let title: String
    var symbol: String?
    let color: Color, filled: Bool
    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
            Text(title)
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
    var body: some View { Button(action: action) { BoxLabel(title: title, symbol: symbol, color: color, filled: filled) }.buttonStyle(Press()) }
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
