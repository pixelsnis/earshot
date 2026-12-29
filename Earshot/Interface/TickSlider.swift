import SwiftUI

/// Drag anywhere across the ticks; the sound follows live. The white tick is the target, and colour grows from it as the sound moves away.
struct TickSlider: View {
    @ObservedObject var tuner: Tuner
    let index: Int
    @State private var dragging = false
    private var axis: Axis { Axis.all[index] }
    private var range: ClosedRange<Double> { tuner.profile?.playing.tuning.range(index) ?? 0...1 }
    private var value: Double { tuner.profile?.playing.gains[index] ?? 0 }
    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                Ticks(fraction: tuner.fresh ? 0.5 : fraction, color: accents[index])
                .frame(maxHeight: .infinity).contentShape(Rectangle().inset(by: -8))
                .pointerStyle(.columnResize)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { if !dragging { dragging = true; tuner.beginEdit() }; set(Double($0.location.x / g.size.width)) }
                    .onEnded { _ in dragging = false; tuner.save() })
            }
            .frame(height: 34)
            Text(axis.name).font(.system(size: 13, weight: .medium)).foregroundStyle(accents[index])
        }
        .sensoryFeedback(.alignment, trigger: abs(offset) < 1e-6) { _, on in on && dragging }       // a tick in the trackpad when it finds the target
        .accessibilityElement().accessibilityLabel(axis.name).accessibilityValue(abs(offset) < 0.05 ? "On target" : String(format: "%+.1f decibels", offset))
        .accessibilityAdjustableAction { tuner.beginEdit(); set(fraction + ($0 == .increment ? 0.1 : -0.1)); tuner.save() }
    }
    private var offset: Double { value - (range.lowerBound + range.upperBound) / 2 }
    private func set(_ wanted: Double) {
        let f = abs(wanted - 0.5) < 0.03 ? 0.5 : wanted     // easy to put back on the target
        tuner.adjust(index, to: range.lowerBound + min(1, max(0, f)) * (range.upperBound - range.lowerBound))
    }
}

/// The colour runs along the ticks when the value glides.
private struct Ticks: View, Animatable {
    var fraction: Double
    let color: Color
    var animatableData: Double { get { fraction } set { fraction = newValue } }
    private let ticks = 11, middle = 5
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<ticks, id: \.self) { i in
                Capsule().fill(i == middle ? .white : color.opacity(0.24 + 0.76 * lit(i))).frame(width: 4, height: i == middle ? 34 : 26)
                if i < ticks - 1 { Spacer(minLength: 0) }
            }
        }
    }
    /// How much of this tick lies between the target and the value.
    private func lit(_ i: Int) -> Double {
        let at = fraction * Double(ticks - 1) - Double(middle), tick = Double(i - middle)
        return at * tick > 0 ? min(1, max(0, abs(at) - abs(tick) + 1)) : 0
    }
}
