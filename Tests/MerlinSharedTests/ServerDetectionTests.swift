import Foundation
import XCTest
@testable import MerlinShared

final class ServerDetectionTests: XCTestCase {
    private func detect(_ answers: [String: String]) async -> ServerDetection.Kind? {
        await ServerDetection.detect(baseURL: "https://example.org") { url in
            answers[url].map { Data($0.utf8) }
        }
    }

    func testNextcloud() async {
        let kind = await detect([
            "https://example.org/index.php/apps/merlin/api/capabilities": #"{"backend":"nextcloud"}"#,
        ])
        XCTAssertEqual(kind, .nextcloud)
    }

    func testStandalone() async {
        let kind = await detect(["https://example.org/api/capabilities": #"{"backend":"standalone"}"#])
        XCTAssertEqual(kind, .standalone)
    }

    func testNoMerlinServer() async {
        let kind = await detect(["https://example.org/api/capabilities": "<html></html>"])
        XCTAssertNil(kind)
    }
}
