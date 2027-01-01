import XCTest

final class UpdateTests: XCTestCase {
    func testVersionOrder() {
        XCTAssertTrue(Release.isNewer("1.0.10", than: "1.0.9"))
        XCTAssertTrue(Release.isNewer("1.1", than: "1.0.9"))
        XCTAssertTrue(Release.isNewer("2.0.0", than: "1.9"))
        XCTAssertFalse(Release.isNewer("1.1", than: "1.1.0"))
        XCTAssertFalse(Release.isNewer("1.0.0", than: "1.0.1"))
    }

    func testReadingAGitHubRelease() {
        func answer(_ asset: String, prerelease: Bool = false) -> Data {
            Data("""
            {"tag_name":"v1.2.0","html_url":"https://github.com/pixelsnis/earshot/releases/tag/v1.2.0","draft":false,"prerelease":\(prerelease),
             "assets":[{"name":"\(asset)","browser_download_url":"https://github.com/pixelsnis/earshot/releases/download/v1.2.0/\(asset)"}]}
            """.utf8)
        }
        XCTAssertEqual(Release(answer("Earshot.zip"))?.version, "1.2.0")
        XCTAssertEqual(Release(answer("Earshot.zip"))?.download.lastPathComponent, "Earshot.zip")
        XCTAssertNil(Release(answer("Source.zip")))
        XCTAssertNil(Release(answer("Earshot.zip", prerelease: true)))
        XCTAssertNil(Release(Data(#"{"message":"Not Found"}"#.utf8)))
    }

    /// Only a notarized copy from the same developer may replace the app.
    func testOtherSignersAreRefused() {
        let apple = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        XCTAssertNil(Signature.team(of: apple))        // signed by Apple, not with a Developer ID
        XCTAssertFalse(Signature.trusts(apple, identifier: "com.apple.calculator", team: "97C62AS2FD"))
        XCTAssertFalse(Signature.trusts(URL(fileURLWithPath: "/nowhere.app"), identifier: "com.aneeshhegde.earshot", team: "97C62AS2FD"))
    }
}
