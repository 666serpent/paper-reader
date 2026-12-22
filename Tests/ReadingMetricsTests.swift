import XCTest
import ReaderCore

final class ReadingMetricsTests: XCTestCase {
    func testSentenceCacheKeepsRecentPairAndRebuildsAfterPressure() {
        var cache = SpeechSegmentCache()
        var chapters = sample().chapters
        let first = cache.segments(for: chapters[0])
        let second = cache.segments(for: chapters[1])
        // Mutate the fixture text under the same ID to distinguish hits
        // from re-tokenization without exposing private cache internals.
        chapters[0].blocks[0].text = "Changed first."
        chapters[1].blocks[0].text = "Changed second."
        XCTAssertEqual(cache.segments(for: chapters[0]).first?.text, first.first?.text)
        _ = cache.segments(for: Chapter(title: "Three", blocks: [ReadingBlock(text: "Third.")]))
        XCTAssertEqual(cache.segments(for: chapters[0]).first?.text, first.first?.text)
        XCTAssertNotEqual(cache.segments(for: chapters[1]).first?.text, second.first?.text)
        cache.removeAll()
        XCTAssertEqual(cache.segments(for: chapters[0]).first?.text, "Changed first.")
        let rebuilt = cache.segments(for: chapters[1])
        XCTAssertEqual(rebuilt.first?.text, "Changed second.")
        XCTAssertEqual(rebuilt.last?.blockID, second.last?.blockID)
    }

    func testResumeTimestampPersistsAndOldLibrariesRemainReadable() throws {
        var book = sample()
        book.position = ReadingPosition(chapter: 0, segment: 1)
        book.resumeSourceSeconds = 1.234
        let encoded = try JSONEncoder().encode(book)
        let restored = try JSONDecoder().decode(Book.self, from: encoded)
        XCTAssertEqual(restored.position, book.position)
        XCTAssertEqual(restored.resumeSourceSeconds, 1.234)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        old.removeValue(forKey: "resumeSourceSeconds")
        let legacy = try JSONDecoder().decode(Book.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(legacy.resumeSourceSeconds)
        XCTAssertEqual(legacy.position, book.position)
    }

    private func sample() -> Book {
        Book(title: "Pace", chapters: [Chapter(title: "One", blocks: [
            ReadingBlock(text: "One two three four five. Six seven eight nine ten."),
            ReadingBlock(text: "Eleven twelve thirteen fourteen fifteen.")
        ]), Chapter(title: "Two", blocks: [ReadingBlock(kind: .heading, text: "Next"), ReadingBlock(text: "Sixteen seventeen eighteen nineteen twenty.")])])
    }
    func testRealAudioPaceScalesImmediatelyWithPlaybackSpeed() {
        var pace = VoicePace()
        pace.record(words: 100, audioSeconds: 30)
        let metrics = ReadingMetrics(book: sample())
        let normal = metrics.estimate(at: ReadingPosition(), elapsedSourceSeconds: 0, speed: 1, pace: pace, finished: false)
        let fast = metrics.estimate(at: ReadingPosition(), elapsedSourceSeconds: 0, speed: 2.5, pace: pace, finished: false)
        XCTAssertTrue(normal.measured)
        XCTAssertEqual(normal.wordsPerMinute, 200)
        XCTAssertEqual(fast.wordsPerMinute, 500)
        XCTAssertEqual(fast.remainingSeconds, normal.remainingSeconds / 2.5, accuracy: 0.0001)
    }
    func testKnownAudioReplacesEstimateAndCurrentPlaybackIsSubtractedOnce() {
        var metrics = ReadingMetrics(book: sample())
        var pace = VoicePace(); pace.record(words: 100, audioSeconds: 30)
        XCTAssertTrue(metrics.record(ReadingPosition(), seconds: 4))
        XCTAssertFalse(metrics.record(ReadingPosition(), seconds: 4))
        XCTAssertTrue(metrics.record(ReadingPosition(chapter: 0, segment: 2), seconds: 2))
        let estimate = metrics.estimate(at: ReadingPosition(), elapsedSourceSeconds: 1.5, speed: 2, pace: pace, finished: false)
        // 4s and 2s are known. Eleven words remain unrendered at 0.3s/word.
        XCTAssertEqual(estimate.remainingSeconds, (4 + 2 + 11 * 0.3 - 1.5) / 2, accuracy: 0.0001)
        let finished = metrics.estimate(at: ReadingPosition(), elapsedSourceSeconds: 1.5, speed: 2, pace: pace, finished: true)
        XCTAssertEqual(finished.remainingSeconds, 0)
        XCTAssertEqual(finished.remainingLabel, "Finished")
    }
    func testReplayAndPreviousParagraphNavigateAcrossChapters() {
        let metrics = ReadingMetrics(book: sample())
        XCTAssertEqual(metrics.paragraphStart(at: ReadingPosition(chapter: 0, segment: 1)), ReadingPosition(chapter: 0, segment: 0))
        XCTAssertEqual(metrics.paragraphStart(at: ReadingPosition(chapter: 1, segment: 1), previous: true), ReadingPosition(chapter: 0, segment: 2))
        XCTAssertEqual(metrics.paragraphStart(at: ReadingPosition(), previous: true), ReadingPosition())
    }
    func testPaceSurvivesPersistenceAndUsesAudioTimeRatherThanRenderTime() throws {
        var pace = VoicePace(); pace.record(words: 100, audioSeconds: 40)
        let restored = try JSONDecoder().decode(VoicePace.self, from: JSONEncoder().encode(pace))
        XCTAssertEqual(restored.secondsPerWord, 0.4, accuracy: 0.0001)
        XCTAssertTrue(restored.isMeasured)
        XCTAssertEqual(ReadingMetrics.countWords("Hello, café! 📖 Read this."), 4)
    }
}
