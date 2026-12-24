import XCTest
@testable import MerlinShared

final class GeniosSearchTests: XCTestCase {
    private let base = "https://bib-voebb.genios.de/searchResult/Alle?requestText="

    private func search(
        url: String = "https://www.welt.de/wirtschaft/a.html",
        title: String = "Mietkauf à la Jusos: Die nächste wirre Idee",
        authors: [String] = ["Michael Höfling"],
        publishedAt: String? = "2026-12-08T06:30:00+01:00",
        loginDomains: [String] = [],
        libraryHost: String = "bib-voebb.genios.de"
    ) -> String? {
        GeniosSearch.url(articleURL: url, title: title, authors: authors, siteName: "WELT",
                         publishedAt: publishedAt, loginDomains: loginDomains,
                         libraryHost: libraryHost)?.absoluteString
    }

    func testAuthorAndDateRange() {
        XCTAssertEqual(search(), base + "%22Michael%20H%C3%B6fling%22&date=from_01.12.2026&date=to_15.12.2026")
        XCTAssertEqual(search(publishedAt: nil), base + "%22Michael%20H%C3%B6fling%22")
        XCTAssertTrue(search(publishedAt: "2026-12-29T10:00:00+00:00")!
            .hasSuffix("&date=from_22.12.2026&date=to_05.01.2027"))
        XCTAssertTrue(search(authors: ["Von Anna Muster und Ben Beispiel"])!
            .hasPrefix(base + "%22Anna%20Muster%22&"))
    }

    func testTitleWordsWithoutPersonalAuthor() {
        for authors in [["dpa"], ["WELT Redaktion"], ["mh"], []] {
            XCTAssertEqual(search(authors: authors, publishedAt: nil), base + "Mietkauf%20Jusos%20n%C3%A4chste")
        }
        XCTAssertEqual(search(title: "Streit um Mietendeckel - DER SPIEGEL", authors: [], publishedAt: nil),
                       base + "Streit%20Mietendeckel")
        XCTAssertNil(search(title: "", authors: []))
    }

    func testLibraryHost() {
        XCTAssertTrue(search(libraryHost: "bib-muenchen.genios.de")!
            .hasPrefix("https://bib-muenchen.genios.de/searchResult/Alle?"))
        XCTAssertNil(search(libraryHost: ""))
        XCTAssertNil(search(libraryHost: "genios.de.example.org"))
        XCTAssertEqual(GeniosSearch.selectedIDs(#"["a","b"]"#), ["a", "b"])
        XCTAssertEqual(GeniosSearch.selectedIDs("kaputt"), [])
    }

    func testDomains() {
        XCTAssertNotNil(search(url: "https://sz-magazin.sueddeutsche.de/a"))
        XCTAssertNil(search(url: "https://example.org/a"))
        XCTAssertNil(search(url: "https://notwelt.de/a"))
        XCTAssertNil(search(url: "merlin-file:1"))
        XCTAssertNil(search(url: "https://taz.de/a"))
        XCTAssertNil(search(loginDomains: ["welt.de"]))
        XCTAssertNotNil(search(loginDomains: ["tagesspiegel.de"]))
    }
}
