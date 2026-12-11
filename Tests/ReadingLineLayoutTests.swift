import XCTest
import AppKit
@testable import ReaderCore

final class ReadingLineLayoutTests: XCTestCase {
    func testWordsOnSameVisualLineShareFocusAndWrappedLinesAdvance() throws {
        try MainActor.assumeIsolated {
            let layout = ReadingLineLayout()
            let text = "📖 A café is a quiet place to read a book and listen to a story."
            layout.storage.setAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 22)]))
            let size = layout.setWidth(180)
            let first = try XCTUnwrap(layout.line(containing: (text as NSString).range(of: "A").location))
            let café = try XCTUnwrap(layout.line(containing: (text as NSString).range(of: "café").location))
            let last = try XCTUnwrap(layout.line(containing: (text as NSString).range(of: "story").location))
            XCTAssertEqual(first.characters, café.characters)
            XCTAssertEqual(first.rect, café.rect)
            XCTAssertGreaterThan(last.rect.midY, first.rect.midY)
            XCTAssertLessThanOrEqual(last.rect.maxY, size.height + 1)
            XCTAssertTrue(NSLocationInRange((text as NSString).range(of: "story").location, last.characters))
        }
    }
    func testFocusReflowsAfterWidthAndFontChange() throws {
        try MainActor.assumeIsolated {
            let layout = ReadingLineLayout()
            let text = "A long paragraph should follow its actual lines when the reader changes text size or rotates the phone."
            layout.storage.setAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 18)]))
            layout.setWidth(400)
            let index = (text as NSString).range(of: "phone").location
            let wide = try XCTUnwrap(layout.line(containing: index))
            layout.setWidth(180)
            let narrow = try XCTUnwrap(layout.line(containing: index))
            XCTAssertGreaterThan(narrow.rect.midY, wide.rect.midY)
            layout.storage.addAttribute(.font, value: NSFont.systemFont(ofSize: 30), range: NSRange(location: 0, length: layout.storage.length))
            layout.setWidth(180)
            let large = try XCTUnwrap(layout.line(containing: index))
            XCTAssertGreaterThan(large.rect.midY, narrow.rect.midY)
        }
    }
}
