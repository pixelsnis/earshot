import SwiftUI

struct RootView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var still

    static func size(_ t: Tuner) -> CGSize {
        let height: CGFloat = switch t.screen {
        case .search: searching
        case .home: if let p = t.profile, !t.engine.eqMacRunning { tuned(p) } else { small }
        default: small
        }
        return CGSize(width: width, height: height)
    }
    private static let width: CGFloat = 408, small: CGFloat = 194, searching: CGFloat = 380
    private static func tuned(_ p: Profile) -> CGFloat { 490 + 21 * CGFloat(Settings.rows(p)) }
    private var page: String { "\(tuner.screen) \(engine.eqMacRunning) \(tuner.profile != nil)" }

    /// Pages keep their own height and hang from the top. Only the window moves, and it uncovers them.
    var body: some View {
        ZStack(alignment: .top) {
            switch tuner.screen {
            case .home:
                if engine.eqMacRunning { sheet(EqMacView(), Self.small) }
                else if let p = tuner.profile { sheet(ProfileView(tuner: tuner, engine: engine, profile: p), Self.tuned(p)) }
                else { sheet(UntunedView(tuner: tuner, engine: engine), Self.small) }
            case .search: sheet(SearchView(tuner: tuner), Self.searching)
            case .ready: sheet(ReadyView(tuner: tuner, engine: engine), Self.small)
            case .pick: if let s = tuner.session { sheet(PickView(tuner: tuner, engine: engine, session: s), Self.small) }
            }
        }
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .background(Color.black.ignoresSafeArea())
        .animation(still ? Motion.fade : Motion.page, value: page)
        .environment(\.colorScheme, .dark)
    }
    private func sheet(_ v: some View, _ height: CGFloat) -> some View {
        v.padding(.top, 4).padding(Shape.padding).frame(width: Self.width, height: height)
            .transition(still ? .opacity : AnyTransition(.blurReplace))
    }
}
