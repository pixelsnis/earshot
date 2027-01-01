import AppKit
import Combine

/// Looks at GitHub for a newer release, and installs it when asked. Nothing else in Earshot uses the network.
@MainActor final class Updater: ObservableObject {
    static let shared = Updater()
    @Published private(set) var available: Release?
    @Published private(set) var checking = false, installing = false
    @Published var automatic = UserDefaults.standard.object(forKey: "checksForUpdates") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "checksForUpdates"); schedule() }
    }
    private var daily: NSBackgroundActivityScheduler?, first: Task<Void, Never>?, started = false
    /// For the check at launch: opened at login, Earshot can be up before the network is.
    private static let patient: URLSession = {
        let c = URLSessionConfiguration.default; c.waitsForConnectivity = true
        return URLSession(configuration: c)
    }()
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private lazy var team = Signature.team(of: Bundle.main.bundleURL)       // reads the whole app, so not at launch

    /// Whether this copy can replace itself. Otherwise the update opens its download page.
    var canInstall: Bool {
        let app = Bundle.main.bundleURL
        return team != nil && !app.path.contains("/AppTranslocation/") && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// Called once at launch. Scripted runs never call it, so they stay off the network.
    func start() { started = true; schedule() }
    private func schedule() {
        daily?.invalidate(); daily = nil; first?.cancel(); first = nil
        guard started, automatic else { return }
        let s = NSBackgroundActivityScheduler(identifier: "com.aneeshhegde.earshot.updates")
        s.repeats = true; s.interval = 24 * 60 * 60; s.tolerance = 60 * 60
        s.schedule { done in Task { @MainActor in await Updater.shared.look(); done(.finished) } }
        daily = s
        first = Task { await look(Self.patient) }
    }

    /// A quiet check. Failures wait for the next one. A release that was taken back is no longer offered.
    private func look(_ session: URLSession = .shared) async { do { available = try await newest(session) } catch {} }

    /// The newest release, if it is newer than this copy.
    private func newest(_ session: URLSession = .shared) async throws -> Release? {
        var request = URLRequest(url: Release.latest, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("GitHub didn’t answer. Try again later.") }
        guard let r = Release(data) else { throw Failure("The latest release has no download. Try again later.") }
        return Release.isNewer(r.version, than: version) ? r : nil
    }

    /// "Check for Updates…": always answers.
    func check() {
        guard !checking, !installing else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                available = try await newest()
                guard let r = available else { await say("Earshot is up to date", "You have version \(version).", ["OK"]); return }
                let first = canInstall ? "Install and Relaunch" : "Open Download Page"
                if await say("Earshot \(r.version) is available", "You have version \(version).", [first, "Later"]) { install() }
            } catch { await say("Couldn’t check for updates", error.localizedDescription, ["OK"]) }
        }
    }

    func install() {
        guard let r = available, !installing else { return }
        guard canInstall, let team else { NSWorkspace.shared.open(r.page); return }
        installing = true
        Task {
            do {
                try await Self.replace(Bundle.main.bundleURL, with: r, team: team, newerThan: version)
                relaunch()
            } catch {
                installing = false
                if await say("Couldn’t install the update", error.localizedDescription, ["Open Download Page", "Cancel"]) { NSWorkspace.shared.open(r.page) }
            }
        }
    }

    /// Downloads, unpacks and checks the new copy next to this one, then swaps them in one step.
    private nonisolated static func replace(_ app: URL, with release: Release, team: String, newerThan version: String) async throws {
        let files = FileManager.default
        let (zip, response) = try await URLSession.shared.download(from: release.download)
        defer { try? files.removeItem(at: zip) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("The download failed.") }
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: staging) }
        let unzip = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-x", "-k", zip.path, staging.path])
        unzip.waitUntilExit()
        let new = staging.appendingPathComponent("Earshot.app")
        guard unzip.terminationStatus == 0 else { throw Failure("The download couldn’t be unpacked, so nothing was changed.") }
        guard Signature.trusts(new, identifier: Bundle.main.bundleIdentifier ?? "", team: team),
              let found = Bundle(url: new)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              Release.isNewer(found, than: version)       // an older copy with a good signature is still no update
        else { throw Failure("The download didn’t pass the signature check, so nothing was changed.") }
        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    /// A small shell waits for this copy to quit, then opens the new one.
    private func relaunch() {
        let wait = "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$1\""
        _ = try? Process.run(URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", wait, String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath])
        NSApp.terminate(nil)
    }

    /// True when the first button was pressed. The run loop opens the alert, because opening it from a task would hold up
    /// the main queue until it closes, and the audio engine needs that queue to follow a change of output.
    @discardableResult private func say(_ title: String, _ text: String, _ buttons: [String]) async -> Bool {
        await withCheckedContinuation { answer in
            RunLoop.main.perform {
                let first = MainActor.assumeIsolated {
                    let a = NSAlert(); a.messageText = title; a.informativeText = text
                    buttons.forEach { a.addButton(withTitle: $0) }
                    NSApp.activate()
                    return a.runModal() == .alertFirstButtonReturn
                }
                answer.resume(returning: first)
            }
        }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }
}
