import SwiftUI

/// Drag anywhere across the ticks; the sound follows live.
struct TickSlider: View {
    @ObservedObject var tuner: Tuner
    let index: Int
    @State private var dragging = false
    private let ticks = 11
    private var axis: Axis { Axis.all[index] }
    private var range: ClosedRange<Double> { tuner.profile?.playing.tuning.range(index) ?? 0...1 }
    private var value: Double { tuner.profile?.playing.gains[index] ?? 0 }
    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(0..<ticks, id: \.self) { i in
                        Capsule().fill(accents[index].opacity(Double(i) <= fraction * Double(ticks - 1) + 0.01 ? 1 : 0.24)).frame(width: 4)
                        if i < ticks - 1 { Spacer(minLength: 0) }
                    }
                }
                .contentShape(Rectangle().inset(by: -8))
                .pointerStyle(.columnResize)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { if !dragging { dragging = true; tuner.beginEdit() }; set(Double($0.location.x / g.size.width)) }
                    .onEnded { _ in dragging = false; tuner.save() })
            }
            .frame(height: 34)
            Text(axis.name).font(.system(size: 13, weight: .medium)).foregroundStyle(accents[index])
        }
        .accessibilityElement().accessibilityLabel(axis.name).accessibilityValue("\(Int((fraction * 100).rounded())) percent")
        .accessibilityAdjustableAction { tuner.beginEdit(); set(fraction + ($0 == .increment ? 0.1 : -0.1)); tuner.save() }
    }
    private func set(_ f: Double) { tuner.adjust(index, to: range.lowerBound + min(1, max(0, f)) * (range.upperBound - range.lowerBound)) }
}
