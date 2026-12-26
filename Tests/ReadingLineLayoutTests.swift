import XCTest
import AppKit
@testable import ReaderCore

final class ReadingLineLayoutTests: XCTestCase {
    func testAutoLockIsRestoredOutsideActiveFocusedNarration() {
        func screen(keepAwake: Bool = true, visible: Bool = true, active: Bool = true,
                    playing: Bool = true, preparing: Bool = false, menu: Bool = false) -> ReadingScreenPolicy {
            ReadingScreenPolicy(keepAwake: keepAwake, readerVisible: visible, sceneActive: active,
                                playing: playing, preparing: preparing, menuPresented: menu)
        }
        XCTAssertTrue(screen().staysAwake)
        XCTAssertTrue(screen().followsPlayback)
        XCTAssertFalse(screen(keepAwake: false).staysAwake)
        XCTAssertTrue(screen(keepAwake: false).followsPlayback)
        for state in [screen(playing: false), screen(visible: false), screen(menu: true),
                      screen(active: false), screen(preparing: true)] {
            XCTAssertFalse(state.staysAwake)
            XCTAssertFalse(state.followsPlayback)
        }
    }
    func testScreenStaysOnWhenNarrationWouldEndWithIt() {
        func awake(playing: Bool, background: Bool) -> Bool {
            ReadingScreenPolicy(keepAwake: false, backgroundListening: background, readerVisible: true, sceneActive: true,
                                playing: playing, preparing: false, menuPresented: false).staysAwake
        }
        XCTAssertTrue(awake(playing: true, background: false))
        XCTAssertFalse(awake(playing: false, background: false))
        XCTAssertFalse(awake(playing: true, background: true))
    }

    func testReadingPlaceVisibilityAccountsForPlayerAndReturnDestination() {
        XCTAssertEqual(ReadingViewport.returnDirection(lineMidY: -20, height: 700, bottomObstruction: 200), .up)
        XCTAssertEqual(ReadingViewport.returnDirection(lineMidY: 550, height: 700, bottomObstruction: 200), .down)
        XCTAssertNil(ReadingViewport.returnDirection(lineMidY: 7, height: 700, bottomObstruction: 200))
        XCTAssertNil(ReadingViewport.returnDirection(lineMidY: 300, height: 700, bottomObstruction: 200))
        for height in [480.0, 700.0, 900.0] {
            let obstruction = 220.0
            let destination = height * ReadingViewport.returnAnchor(height: height, bottomObstruction: obstruction)
            XCTAssertNil(ReadingViewport.returnDirection(lineMidY: destination, height: height, bottomObstruction: obstruction))
            XCTAssertLessThan(destination, height - obstruction)
        }
        XCTAssertNil(ReadingViewport.returnDirection(lineMidY: .nan, height: 700, bottomObstruction: 200))
        XCTAssertEqual(ReadingViewport.returnAnchor(height: 0, bottomObstruction: 200), 0.5)
    }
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
            var transition = ReadingFollowMotion.Transition()
            let anchor = UUID()
            for _ in 0..<rate { value = transition.offset(current: value, target: 100, elapsed: 1 / Double(rate), anchor: anchor, reduceMotion: false) }
            return value
        }
        XCTAssertEqual(follow(rate: 60), follow(rate: 120), accuracy: 0.01)
        XCTAssertGreaterThan(follow(rate: 60), 99)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(displayMaximum: 120), 120)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(displayMaximum: 60), 60)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(displayMaximum: 120, selection: .standard), 60)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(displayMaximum: 60, selection: .proMotion), 60)
        XCTAssertEqual(ReadingFollowMotion.preferredRate(displayMaximum: 30, selection: .proMotion), 30)
        var transition = ReadingFollowMotion.Transition()
        XCTAssertEqual(transition.offset(current: 0, target: 100, elapsed: 0.01, anchor: UUID(), reduceMotion: true), 100)
    }

    func testParagraphTransitionSettlesWithoutOvershootOrTrailingLag() {
        var transition = ReadingFollowMotion.Transition()
        let first = UUID(), next = UUID()
        var value = transition.offset(current: 0, target: 0, elapsed: 1, anchor: first, reduceMotion: false)
        for _ in 0..<30 {
            let moved = transition.offset(current: value, target: 80, elapsed: 1.0 / 120, anchor: next, reduceMotion: false)
            XCTAssertGreaterThanOrEqual(moved, value); XCTAssertLessThanOrEqual(moved, 80)
            value = moved
        }
        XCTAssertEqual(value, 80, accuracy: 0.001)
        XCTAssertEqual(transition.offset(current: value, target: 80.5, elapsed: 1.0 / 120, anchor: next, reduceMotion: false), 80.5, accuracy: 0.001)
    }

    func testPlannedFollowingMatchesFollowingFrameByFrame() throws {
        func target(_ seconds: Double) -> ReadingFollowPlan.Target? {
            seconds < 8 ? .init(offset: 500 + seconds * 30, word: NSRange(location: Int(seconds * 4), length: 1)) : nil
        }
        let plan = try XCTUnwrap(ReadingFollowPlan(from: 460, scale: 3, limit: 10, travel: 400, reduceMotion: false, target: target))
        XCTAssertEqual(plan.seconds, 8, accuracy: 0.01, "It ends where the voice is no longer known")
        XCTAssertEqual(plan.words.count, 32)
        XCTAssertEqual(plan.words[5].seconds, 1.25, accuracy: 0.005)
        for offset in plan.offsets { XCTAssertEqual(offset.value * 3, (offset.value * 3).rounded(), accuracy: 0.0001, "Only whole pixels are visible") }
        // Ninety pixels a second, a little more while the page catches up.
        XCTAssertLessThan(plan.offsets.count, 860)
        var transition = ReadingFollowMotion.Transition()
        var value = 460.0
        let anchor = UUID()
        for frame in 0..<480 {
            let time = Double(frame) / 60
            value = transition.offset(current: value, target: try XCTUnwrap(target(time)).offset, elapsed: frame == 0 ? 0 : 1.0 / 60, anchor: anchor, reduceMotion: false)
            XCTAssertEqual(try XCTUnwrap(plan.offsets.last { $0.seconds <= time + 0.0001 }).value, value, accuracy: 0.2)
        }
    }

    func testPlanStaysWithinTheTextDrawnBeforehand() throws {
        func plan(reduceMotion: Bool) throws -> ReadingFollowPlan {
            try XCTUnwrap(ReadingFollowPlan(from: 0, scale: 3, limit: 10, travel: 400, reduceMotion: reduceMotion) { .init(offset: 9_000 + $0 * 100, word: nil) })
        }
        let far = try plan(reduceMotion: false)
        XCTAssertEqual(try XCTUnwrap(far.offsets.first).value, 8_600)
        XCTAssertEqual(try XCTUnwrap(far.offsets.last).value, 9_400, accuracy: 2)
        XCTAssertEqual(far.seconds, 4, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(try plan(reduceMotion: true).offsets.first).value, 9_000)
        XCTAssertNil(ReadingFollowPlan(from: 0, scale: 3, limit: 10, travel: 400, reduceMotion: false) { _ in nil })
    }

    func testStillPageTurnsAtItsEndAndKeepsTheLinesBefore() {
        func page(top: Double, page: Double) -> Double { ReadingPageTurn.offset(top: top, bottom: top + 30, page: page, height: 800) }
        XCTAssertEqual(page(top: 1_100, page: 1_000), 1_000)
        XCTAssertEqual(page(top: 1_690, page: 1_000), 1_000)
        let turned = page(top: 1_720, page: 1_000)
        XCTAssertEqual(turned, 1_608, accuracy: 0.001)
        XCTAssertEqual(page(top: 1_720, page: turned), turned, "One turn is enough")
        XCTAssertEqual(page(top: 500, page: 1_000), 388, accuracy: 0.001, "Also after going back")
    }

    func testLinePacingContinuesAcrossWordPausesAndHandlesWrappedWord() {
        let words = [ReadingTimedWord(range: NSRange(location: 0, length: 4), start: 0, end: 0.2),
                     ReadingTimedWord(range: NSRange(location: 5, length: 4), start: 0.8, end: 1)]
        let line = NSRange(location: 10, length: 9)
        let before = ReadingLinePace.character(at: 0.4, line: line, words: words, sourceOffset: 10, fallback: -1)
        let after = ReadingLinePace.character(at: 0.6, line: line, words: words, sourceOffset: 10, fallback: -1)
        XCTAssertEqual(before, 13.6, accuracy: 0.001); XCTAssertEqual(after, 15.4, accuracy: 0.001)
        let word = [ReadingTimedWord(range: NSRange(location: 0, length: 10), start: 0, end: 1)]
        XCTAssertEqual(ReadingLinePace.character(at: 0.25, line: NSRange(location: 0, length: 5), words: word, sourceOffset: 0, fallback: -1), 2.5, accuracy: 0.001)
        XCTAssertEqual(ReadingLinePace.character(at: 0.75, line: NSRange(location: 5, length: 5), words: word, sourceOffset: 0, fallback: -1), 7.5, accuracy: 0.001)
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
