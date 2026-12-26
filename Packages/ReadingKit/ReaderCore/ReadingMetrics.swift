import Foundation
import NaturalLanguage

public struct VoicePace: Codable, Sendable {
    public private(set) var words: Double = 0
    public private(set) var audioSeconds: Double = 0
    public init() {}
    public var isMeasured: Bool { words >= 12 && audioSeconds > 3 }
    public var secondsPerWord: Double { isMeasured ? audioSeconds / words : 60.0 / 180.0 }
    public mutating func record(words count: Int, audioSeconds seconds: Double) {
        guard count > 0, seconds.isFinite, seconds > 0 else { return }
        // Retain roughly 500 words of recent, voice-specific evidence. Both
        // quantities decay together, preserving their measured ratio.
        let retention = max(0, 1 - Double(count) / 500)
        words = words * retention + Double(count)
        audioSeconds = audioSeconds * retention + seconds
    }
}

public struct ListeningEstimate: Equatable, Sendable {
    public let wordsPerMinute: Int
    public let remainingSeconds: Double
    public let measured: Bool
    public init(wordsPerMinute: Int = 180, remainingSeconds: Double = 0, measured: Bool = false) {
        self.wordsPerMinute = wordsPerMinute; self.remainingSeconds = remainingSeconds; self.measured = measured
    }
    public var remainingLabel: String {
        guard remainingSeconds > 0 else { return "Finished" }
        let minutes = max(1, Int(ceil(remainingSeconds / 60)))
        if remainingSeconds < 60 { return "Less than 1 min left" }
        if minutes < 60 { return "About \(minutes) min left" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "About \(hours) hr left" : "About \(hours) hr \(rest) min left"
    }
}

/// Counts the text once. Known audio durations are exact; the unrendered
/// remainder uses measured seconds per word for the selected voice.
public struct ReadingMetrics: Sendable {
    private struct Entry: Sendable {
        let position: ReadingPosition
        let blockID: UUID
        let heading: Bool
        let words: Int
        let priorWords: Int
    }
    private var entries: [Entry] = []
    private var indices: [ReadingPosition: Int] = [:]
    private var measured: [Int: Double] = [:]
    public private(set) var totalWords = 0
    public init(book: Book) {
        // Making a tokenizer takes longer than using it.
        let tokenizer = NLTokenizer(unit: .word)
        for (chapter, value) in book.chapters.enumerated() {
            for segment in SpeechSegment.make(from: value) {
                let position = ReadingPosition(chapter: chapter, segment: segment.id)
                let count = Self.countWords(segment.text, with: tokenizer)
                indices[position] = entries.count
                entries.append(Entry(position: position, blockID: segment.blockID, heading: segment.heading, words: count, priorWords: totalWords))
                totalWords += count
            }
        }
    }
    public static func countWords(_ text: String, with tokenizer: NLTokenizer = NLTokenizer(unit: .word)) -> Int {
        tokenizer.string = text
        var count = 0
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            if text[range].contains(where: { $0.isLetter || $0.isNumber }) { count += 1 }
            return true
        }
        return count
    }
    public func wordCount(at position: ReadingPosition) -> Int {
        indices[position].map { entries[$0].words } ?? 0
    }
    /// Returns true only for the first observation of this sentence. Replaying
    /// a cached paragraph must not keep adding the same evidence to the pace.
    @discardableResult public mutating func record(_ position: ReadingPosition, seconds: Double) -> Bool {
        guard let index = indices[position], seconds.isFinite, seconds > 0 else { return false }
        let first = measured[index] == nil
        measured[index] = seconds
        return first
    }
    public func estimate(at position: ReadingPosition, elapsedSourceSeconds: Double, speed: Float, pace: VoicePace, finished: Bool) -> ListeningEstimate {
        let rate = Double(min(5, max(0.5, speed.isFinite ? speed : 1)))
        let wpm = max(1, Int((60 / pace.secondsPerWord * rate).rounded()))
        guard !finished, let current = indices[position] else { return ListeningEstimate(wordsPerMinute: wpm, remainingSeconds: 0, measured: pace.isMeasured) }
        var unknownWords = totalWords - entries[current].priorWords
        var knownSeconds: Double = 0
        for (index, seconds) in measured where index >= current {
            unknownWords -= entries[index].words
            knownSeconds += seconds
        }
        let currentDuration = measured[current] ?? Double(entries[current].words) * pace.secondsPerWord
        let elapsed = min(currentDuration, max(0, elapsedSourceSeconds.isFinite ? elapsedSourceSeconds : 0))
        let remaining = max(0, knownSeconds + Double(max(0, unknownWords)) * pace.secondsPerWord - elapsed) / rate
        return ListeningEstimate(wordsPerMinute: wpm, remainingSeconds: remaining, measured: pace.isMeasured)
    }
    public func remainingWordCount(at position: ReadingPosition, elapsedSourceSeconds: Double, secondsPerWord: Double) -> Double {
        guard let current = indices[position] else { return 0 }
        let duration = measured[current] ?? Double(entries[current].words) * max(0.01, secondsPerWord)
        let fraction = duration > 0 ? min(1, max(0, elapsedSourceSeconds / duration)) : 0
        return max(0, Double(totalWords - entries[current].priorWords) - Double(entries[current].words) * fraction)
    }
    public func paragraphStart(at position: ReadingPosition, previous: Bool = false) -> ReadingPosition? {
        guard let current = indices[position] else { return entries.first?.position }
        let block = entries[current].blockID
        let start = entries.firstIndex { $0.blockID == block } ?? current
        if previous, start > 0, let prior = entries[..<start].last(where: { !$0.heading }) {
            return entries.first { $0.blockID == prior.blockID }?.position
        }
        return entries[start].position
    }
}

public enum ReaderTapAction: String, CaseIterable, Identifiable, Sendable {
    case replayParagraph, previousParagraph, pauseResume, showControls, none
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .replayParagraph: return "Replay paragraph"
        case .previousParagraph: return "Previous paragraph"
        case .pauseResume: return "Pause / resume"
        case .showControls: return "Pause & show controls"
        case .none: return "Do nothing"
        }
    }
}
