import XCTest
@testable import ReaderCore

final class ReaderExpansionTests: XCTestCase {
    func testAppearanceRoundTripAndBoundsProtectLayout() throws {
        var value = ReaderAppearance(); value.fontSize = 10; value.alignment = .justified; value.focusHeight = 0.75; value.fontName = "CustomFont"
        let restored = try JSONDecoder().decode(ReaderAppearance.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(restored, value)
        value.fontSize = .infinity; value.lineHeight = -5; value.margins = 900; value.focusHeight = 3
        let safe = value.validated()
        XCTAssertEqual(safe.fontSize, 18); XCTAssertEqual(safe.lineHeight, 1); XCTAssertEqual(safe.margins, 64); XCTAssertEqual(safe.focusHeight, 0.8)
    }
    func testFrozenPaceAppliesToWholeBookAndOnlyScalesWithSpeed() throws {
        let snapshot = BookPaceSnapshot(voice: "af_bella", words: 100, sourceSeconds: 30)
        let one = snapshot.estimate(remainingWords: 20_000, speed: 1, finished: false)
        let five = snapshot.estimate(remainingWords: 20_000, speed: 5, finished: false)
        XCTAssertEqual(one.wordsPerMinute, 200); XCTAssertEqual(five.wordsPerMinute, 1000)
        XCTAssertEqual(one.remainingSeconds, 6000, accuracy: 0.01); XCTAssertEqual(five.remainingSeconds, 1200, accuracy: 0.01)
        XCTAssertEqual(try JSONDecoder().decode(BookPaceSnapshot.self, from: JSONEncoder().encode(snapshot)), snapshot)
        XCTAssertEqual(snapshot.estimate(remainingWords: 200, speed: 1, finished: true).remainingSeconds, 0)
    }
    func testSoundscapesAreDistinctAudibleFiniteAndSmall() {
        var fingerprints: Set<Int> = []
        for scene in Soundscape.allCases where scene != .off {
            let values = SoundscapeSynthesizer.samples(for: scene, seconds: 2)
            XCTAssertTrue(values.allSatisfy(\.isFinite)); XCTAssertTrue(values.contains { abs($0) > 0.02 })
            XCTAssertLessThan(values.count * 4, 200_000)
            XCTAssertLessThan(abs(values.first! - values.last!), 0.2)
            fingerprints.insert(Int(values.prefix(3000).enumerated().reduce(0.0) { $0 + Double($1.element) * Double($1.offset) }))
        }
        XCTAssertEqual(fingerprints.count, 5)
        XCTAssertTrue(SoundscapeSynthesizer.samples(for: .off).isEmpty)
    }
    func testOPDS2RelativeAcquisitionsSearchAndPagination() throws {
        let data = Data(#"{"metadata":{"title":"Books"},"links":[{"rel":"search","href":"search{?query,title}"},{"rel":"next","href":"/page/2"}],"publications":[{"metadata":{"title":"A Book","author":[{"name":"An Author"}],"identifier":"one"},"links":[{"href":"book.epub","rel":"http://opds-spec.org/acquisition/open-access","type":"application/epub+zip"}],"images":[{"href":"cover.jpg","type":"image/jpeg"}]}]}"#.utf8)
        let base = URL(string: "https://example.com/opds/catalog.json")!
        let page = try CatalogParser.parse(data, base: base)
        XCTAssertEqual(page.title, "Books"); XCTAssertEqual(page.entries.first?.author, "An Author")
        XCTAssertEqual(page.entries.first?.download(base: base)?.absoluteString, "https://example.com/opds/book.epub")
        XCTAssertEqual(page.next(base: base)?.absoluteString, "https://example.com/page/2")
        let search = try XCTUnwrap(CatalogParser.searchURL(template: page.searchTemplate!, query: "a & b", base: base))
        XCTAssertEqual(URLComponents(url: search, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "a & b")
    }
    func testGroupedCatalogAndAcquisitionRelationArrays() throws {
        let data = Data(#"{"metadata":{"title":"Groups"},"groups":[{"metadata":{"title":"New"},"publications":[{"metadata":{"title":"Grouped Book"},"links":[{"href":"book.epub","rel":["alternate","http://opds-spec.org/acquisition/open-access"],"type":"application/epub+zip"}]}],"navigation":[{"title":"All books","href":"all"}]}]}"#.utf8)
        let base = URL(string: "https://example.com/opds/")!
        let page = try CatalogParser.parse(data, base: base)
        XCTAssertEqual(page.entries.count, 2)
        XCTAssertEqual(page.entries.first?.download(base: base)?.path, "/opds/book.epub")
        XCTAssertEqual(page.entries.last?.navigation(base: base)?.path, "/opds/all")
        XCTAssertEqual(OnlineSource.annasArchive.urls.count, 3)
    }
    func testOPDSAtomAuthorsEntitiesAndUnsafeLinks() throws {
        let data = Data(#"<feed xmlns="http://www.w3.org/2005/Atom"><title>Classics</title><entry><id>one</id><title>Tea &amp; Books</title><author><name>Writer</name></author><link rel="http://opds-spec.org/acquisition" type="application/pdf" href="/book.pdf"/></entry></feed>"#.utf8)
        let base = URL(string: "https://example.com/catalog")!
        let page = try CatalogParser.parse(data, base: base)
        XCTAssertEqual(page.entries.first?.title, "Tea & Books"); XCTAssertEqual(page.entries.first?.author, "Writer")
        XCTAssertEqual(page.entries.first?.download(base: base)?.path, "/book.pdf")
        XCTAssertNil(CatalogParser.resolve("javascript:alert(1)", base: base))
        XCTAssertNil(CatalogParser.resolve("file:///private/secret", base: base))
        XCTAssertNil(OnlineSource.validURL("https://user:password@example.com"))
        XCTAssertThrowsError(try CatalogParser.parse(Data("<html>Not a feed</html>".utf8), base: base))
    }
}
