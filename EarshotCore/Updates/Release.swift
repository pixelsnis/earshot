import Foundation
import Security

/// The newest release on GitHub, which is all Earshot knows about updates. There is no server of its own.
struct Release: Equatable {
    let version: String, download: URL, page: URL
    static let latest = URL(string: "https://api.github.com/repos/pixelsnis/earshot/releases/latest")!
    static let asset = "Earshot.zip"        // the name the release workflow gives the app

    /// nil when there is nothing to install: a draft, a pre-release, or no app attached.
    init?(_ data: Data) {
        struct Answer: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let tag_name: String, html_url: URL, draft: Bool, prerelease: Bool, assets: [Asset]
        }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), !a.draft, !a.prerelease,
              let file = a.assets.first(where: { $0.name == Release.asset }) else { return nil }
        version = a.tag_name.hasPrefix("v") ? String(a.tag_name.dropFirst()) : a.tag_name
        download = file.browser_download_url; page = a.html_url
    }

    /// Compares number by number, so 1.0.10 follows 1.0.9 and 1.1 is the same as 1.1.0.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

/// Who signed a copy of the app. A download replaces this copy only if the same developer signed it and Apple notarized it.
enum Signature {
    /// Apple's own certificates, ending in a Developer ID one. Builds made from source don't pass.
    private static let developerID = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"

    /// The developer team of the app at this path, if it is signed with a Developer ID.
    static func team(of app: URL) -> String? {
        guard let code = code(app), passes(code, developerID) else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// Intact, notarized, this app, from this team.
    static func trusts(_ app: URL, identifier: String, team: String) -> Bool {
        guard let code = code(app) else { return false }
        return passes(code, "identifier \"\(identifier)\" and \(developerID) and certificate leaf[subject.OU] = \"\(team)\" and notarized")
    }

    private static func code(_ app: URL) -> SecStaticCode? {
        var code: SecStaticCode?
        return SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess ? code : nil
    }
    private static func passes(_ code: SecStaticCode, _ text: String) -> Bool {
        var rule: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &rule) == errSecSuccess else { return false }
        let all = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, all, rule) == errSecSuccess
    }
}
