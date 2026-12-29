import Foundation

/// Up to version 2.4.1 the app was "local.earshot". macOS keeps settings per app ID, so sounds saved then have to be brought along.
enum PreviousAppID {
    static let id = "local.earshot"

    /// Copies the saved sounds once, before anything is saved under the new ID. The old copy stays where it is.
    static func bringSounds(to store: UserDefaults, from old: String = id) {
        guard store.data(forKey: "shelf") == nil, let saved = store.persistentDomain(forName: old) else { return }
        for key in ["shelf", "profile"] { if let d = saved[key] as? Data { store.set(d, forKey: key) } }
    }
}
