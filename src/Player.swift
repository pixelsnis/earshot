import AppKit

/// Starts the listener's own music, whichever app it is in.
enum Player {
    /// What the keyboard's play key does. MediaRemote is Apple's private framework: the public route needs Accessibility access,
    /// far too much to ask for one button. If it ever goes away this does nothing, and open() steps in.
    static func play() {
        typealias Send = @convention(c) (Int32, CFDictionary?) -> Bool
        guard let lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let send = dlsym(lib, "MRMediaRemoteSendCommand") else { return }
        _ = unsafeBitCast(send, to: Send.self)(0, nil)      // 0 is play, never pause, so pressing twice is harmless
    }
    /// Nothing was ready to resume: bring up a music app to choose a song in.
    static func open() {
        let apps = ["com.spotify.client", "com.apple.Music"]
        let id = apps.first { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } ?? apps.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        guard let id, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
