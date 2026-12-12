import XCTest
import AppKit
@testable import ReaderCore

final class ReadingLineLayoutTests: XCTestCase {
    func testWordHitTestingUsesGlyphsAndUnicodeSourceOffsets() throws {
        try MainActor.assumeIsolated {
            let layout = ReadingLineLayout()
            let text = "📖 Café time. Café again, with enough words to wrap onto another line."
            layout.storage.setAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 22)]))
            let size = layout.setWidth(190)
            let source = text as NSString
            let first = source.range(of: "Café")
            let second = source.range(of: "Café", options: [], range: NSRange(location: NSMaxRange(first), length: source.length - NSMaxRange(first)))
            for word in [first, second, source.range(of: "another")] {
                let glyphs = layout.manager.glyphRange(forCharacterRange: word, actualCharacterRange: nil)
                let rect = layout.manager.boundingRect(forGlyphRange: glyphs, in: layout.container)
                XCTAssertEqual(layout.word(at: CGPoint(x: rect.midX, y: rect.midY)), word)
            }
            XCTAssertNil(layout.word(at: CGPoint(x: -1, y: 10)))
            XCTAssertNil(layout.word(at: CGPoint(x: 180, y: size.height + 30)))
            let space = source.range(of: " time").location
            let glyphs = layout.manager.glyphRange(forCharacterRange: NSRange(location: space, length: 1), actualCharacterRange: nil)
            let rect = layout.manager.boundingRect(forGlyphRange: glyphs, in: layout.container)
            XCTAssertNil(layout.word(at: CGPoint(x: rect.midX, y: rect.midY)))
        }
    }

    func testFollowingHasTheSameTimingAtSixtyAndOneTwentyFrames() {
        func follow(rate: Int) -> Double {
            var value = 0.0
            for _ in 0..<rate { value = ReadingFollowMotion.nextOffset(current: value, target: 100, elapsed: 1 / Double(rate), reduceMotion: false) }
            return value
        }
        XCTAssertEqual(follow(rate: 60), follow(rate: 120), accuracy: 0.01)
        XCTAssertGreaterThan(follow(rate: 60), 99)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(distance: 10, displayMaximum: 120, lowPower: false), 60)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(distance: 200, displayMaximum: 120, lowPower: false), 120)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(distance: 200, displayMaximum: 120, lowPower: true), 60)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(distance: 200, displayMaximum: 60, lowPower: false), 60)
        XCTAssertEqual(ReadingFollowMotion.nextOffset(current: 0, target: 100, elapsed: 0.01, reduceMotion: true), 100)
    }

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
