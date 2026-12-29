import SwiftUI

/// The exact numbers, as the export writes them. Only the high pass stays in Earshot.
struct Settings: View {
    let filters: [Filter], preamp: Double
    private static let names: [Filter.Kind: String] = [.peak: "Peak", .lowShelf: "Low shelf", .highShelf: "High shelf", .highPass: "High pass"]
    /// Room for the longer of the two lists, so nothing jumps when switching between them.
    static func rows(_ p: Profile) -> Int { max(p.mine.filters.count, p.aimed.filters.count) + 1 }

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(filters.indices, id: \.self) { i in
                let f = filters[i]
                row(Self.names[f.kind]!, String(format: "%.0f Hz", f.freq), f.kind == .highPass ? "" : String(format: "%+.1f dB", f.gain), String(format: "Q %.2f", f.q),
                    i < accents.count ? accents[i] : quiet)
            }
            row("Preamp", "", String(format: "%+.1f dB", preamp), "", .white)
        }
        .font(.system(size: 12, weight: .medium)).monospacedDigit()
    }
    private func row(_ kind: String, _ freq: String, _ gain: String, _ q: String, _ color: Color) -> some View {
        GridRow {
            Text(kind).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
            Text(freq).frame(width: 74, alignment: .trailing)
            Text(gain).frame(width: 74, alignment: .trailing)
            Text(q).foregroundStyle(quiet).frame(width: 60, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }
}
