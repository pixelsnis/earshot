import AppKit
import SwiftUI

let accents: [Color] = [
    Color(red: 1.00, green: 0.48, blue: 0.20), // bass
    Color(red: 0.96, green: 0.40, blue: 0.72), // warmth
    Color(red: 0.42, green: 0.90, blue: 0.96), // vocals
    Color(red: 1.00, green: 0.90, blue: 0.32), // treble
]
let quiet = Color(white: 0.62)

/// Corners nest: every inner radius is the radius around it minus the gap between them.
enum Shape {
    static let window: CGFloat = if #available(macOS 26, *) { 20 } else { 10 }     // the system popover's own corner
    static let padding: CGFloat = 10
    static let box = inside(window, padding)
    static func inside(_ outer: CGFloat, _ gap: CGFloat) -> CGFloat { max(5, outer - gap) }
    static func rect(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}
/// Every timing in the app. Nothing bounces, and nothing waits for an animation to end.
enum Motion {
    static let press = Animation.easeOut(duration: 0.12), fade = Animation.easeOut(duration: 0.15), quick = Animation.easeOut(duration: 0.18)
    static let page = Animation.smooth(duration: 0.28)
    static let glide = Animation.smooth(duration: 0.4)      // one sound turning into another: graph and sliders together
    static let reveal = Animation.smooth(duration: 0.8)     // once, after the last pick
    static let window = Spring(duration: 0.32, bounce: 0)
    static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static func glide(_ change: () -> Void) { withAnimation(still ? nil : glide, change) }
}
extension View {
    /// Text and graphics sit a little further in than boxes, in line with the text inside a list row.
    func inset() -> some View { padding(.horizontal, 8) }
}

struct Title: View {
    let text: String
    var color = Color.white
    @Environment(\.accessibilityReduceMotion) private var still
    init(_ t: String, color: Color = .white) { text = t; self.color = color }
    var body: some View {
        ZStack(alignment: .leading) {       // the blur keeps two titles from being read over each other
            Text(text).font(.system(size: 20, weight: .semibold)).foregroundStyle(color).lineLimit(1).id(text).transition(still ? .opacity : AnyTransition(.blurReplace))
        }
    }
}
