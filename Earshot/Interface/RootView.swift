import SwiftUI

struct RootView: View {
    @ObservedObject var tuner: Tuner
    @ObservedObject var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var still

    static func size(_ t: Tuner) -> CGSize {
        let height: CGFloat = switch t.screen {
        case .search: 380
        case .home: if let p = t.profile, !t.engine.eqMacRunning { 490 + 21 * CGFloat(Settings.rows(p)) } else { 194 }
        default: 194
        }
        return CGSize(width: 408, height: height)
    }
    private var page: String { "\(tuner.screen) \(tuner.session?.index ?? 0) \(tuner.profile?.id.uuidString ?? "")" }

    var body: some View {
        ZStack {
            switch tuner.screen {
            case .home:
                if engine.eqMacRunning { EqMacView().transition(swap) }
                else if let p = tuner.profile { ProfileView(tuner: tuner, engine: engine, profile: p).id(p.id).transition(swap) }
                else { UntunedView(tuner: tuner, engine: engine).transition(swap) }
            case .search: SearchView(tuner: tuner).transition(swap)
            case .ready: ReadyView(tuner: tuner, engine: engine).transition(swap)
            case .pick: if let s = tuner.session { PickView(tuner: tuner, engine: engine, session: s).id(s.index).transition(swap) }
            }
        }
        .padding(.top, 4).padding(Shape.padding)
        .frame(width: Self.size(tuner).width, height: Self.size(tuner).height)
        .background(Color.black.ignoresSafeArea())
        .animation(still ? nil : .smooth(duration: 0.28), value: page)
        .environment(\.colorScheme, .dark)
    }
    private var swap: AnyTransition { still ? .opacity : AnyTransition(.blurReplace) }
}
