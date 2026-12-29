import SwiftUI

/// What reaches your ears, over the untouched headphone and the target. Your own sound stays behind, faintly, while the target plays.
/// It glides when the tuner says so (Motion.glide) and follows a slider directly.
struct Curve: View {
    let profile: Profile, original: Bool
    private static let labels: CGFloat = 18
    private static func x(_ f: Double) -> Double { log(f / 20) / log(1000) }
    private var stock: [Double]? { profile.target.stock }
    private var name: String { profile.target.target ?? "" }

    var body: some View {
        let s = profile.playing
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 13) {
                key("You", StrokeStyle(lineWidth: 3, lineCap: .round), Self.colors)
                if stock != nil {
                    key("Stock", StrokeStyle(lineWidth: 2, lineCap: .round), AnyShapeStyle(Color(white: 0.5)))
                    key(name, Self.dotted, AnyShapeStyle(.white))
                }
                HStack { if profile.onTarget { key("My picks", StrokeStyle(lineWidth: 2, lineCap: .round), Self.colors).opacity(0.6).transition(.opacity) } }
                    .animation(Motion.quick, value: profile.onTarget)
            }
            ZStack {
                Canvas { ctx, size in
                    let y = size.height / 2
                    ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(Color(white: 0.18)), lineWidth: 1)
                }
                if let stock { Line(stock).stroke(Color(white: 0.5), style: StrokeStyle(lineWidth: 2, lineJoin: .round)) }
                ZStack { if profile.onTarget { Line(profile.mine.tuning.heard(profile.mine.filters)).stroke(Self.colors, style: StrokeStyle(lineWidth: 2, lineJoin: .round)).opacity(0.4).transition(.opacity) } }
                    .animation(Motion.quick, value: profile.onTarget)
                Line(s.tuning.heard(original ? [] : s.filters)).stroke(Self.colors, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                if let r = profile.target.reference { Line(r).stroke(Self.fading, style: Self.dotted) }
            }
            .padding(.bottom, Self.labels)
            .overlay {
                Canvas { ctx, size in
                    for (f, t, anchor) in [(20.0, "20 Hz", UnitPoint.bottomLeading), (200, "200", .bottom), (2000, "2k", .bottom), (20000, "20k", .bottomTrailing)] {
                        ctx.draw(Text(t).font(.system(size: 11)).foregroundStyle(quiet), at: CGPoint(x: Self.x(f) * size.width, y: size.height), anchor: anchor)
                    }
                }
            }
            .accessibilityElement().accessibilityLabel("The sound you hear, compared with stock and the target")
        }
    }
    private static let dotted = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.5, 4.5])
    /// Measurements of the same headphone disagree in the high treble, so the target gives way there.
    private static let fading = LinearGradient(stops: [.init(color: .white, location: x(5000)), .init(color: .clear, location: x(14000))], startPoint: .leading, endPoint: .trailing)
    private static let colors = AnyShapeStyle(LinearGradient(stops: Axis.all.enumerated().map { .init(color: accents[$0], location: x($1.freq)) }, startPoint: .leading, endPoint: .trailing))
    private func key(_ name: String, _ style: StrokeStyle, _ color: AnyShapeStyle) -> some View {
        HStack(spacing: 6) {
            Path { $0.move(to: CGPoint(x: 1, y: 5)); $0.addLine(to: CGPoint(x: 19, y: 5)) }.stroke(color, style: style).frame(width: 20, height: 10)
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(quiet).lineLimit(1).fixedSize()
        }
    }
}

/// A response that can glide into another one.
struct Line: SwiftUI.Shape {
    struct Values: VectorArithmetic {
        var v: [Double]
        static let zero = Values(v: [])
        private static func each(_ a: Values, _ b: Values, _ f: (Double, Double) -> Double) -> Values {
            Values(v: (0..<max(a.v.count, b.v.count)).map { f($0 < a.v.count ? a.v[$0] : 0, $0 < b.v.count ? b.v[$0] : 0) })
        }
        static func + (a: Values, b: Values) -> Values { each(a, b, +) }
        static func - (a: Values, b: Values) -> Values { each(a, b, -) }
        mutating func scale(by k: Double) { v = v.map { $0 * k } }
        var magnitudeSquared: Double { v.reduce(0) { $0 + $1 * $1 } }
    }
    var animatableData: Values
    private let limit = 15.0
    init(_ v: [Double]) { animatableData = Values(v: v) }
    func path(in r: CGRect) -> Path {
        var p = Path(), pen = false
        let v = animatableData.v
        for (i, db) in v.enumerated() {
            guard abs(db) < limit else { pen = false; continue }
            let q = CGPoint(x: r.minX + CGFloat(i) / CGFloat(v.count - 1) * r.width, y: r.minY + CGFloat((limit - db) / (2 * limit)) * r.height)
            if pen { p.addLine(to: q) } else { p.move(to: q); pen = true }
        }
        return p
    }
}
