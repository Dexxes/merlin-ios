import XCTest
@testable import MerlinShared

final class UnsupportedSitesTests: XCTestCase {
    private let list = Data(#"{"domains":["zeit.de","_.example.com"]}"#.utf8)

    func testMatchesLikeTheServer() {
        XCTAssertEqual(UnsupportedSites.match("https://www.zeit.de/a", listResponse: list), "zeit.de")
        XCTAssertEqual(UnsupportedSites.match("https://a.example.com/", listResponse: list), "a.example.com")
        XCTAssertNil(UnsupportedSites.match("https://example.com/", listResponse: list))
        XCTAssertNil(UnsupportedSites.match("https://magazin.zeit.de/", listResponse: list))
        XCTAssertNil(UnsupportedSites.match("https://zeit.de/", listResponse: Data("<html>".utf8)))
    }
}
