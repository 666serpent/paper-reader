import Foundation
import NaturalLanguage

public struct ReadingBlock: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case paragraph, heading, image }
    public var id: UUID
    public var kind: Kind
    public var text: String
    public var asset: String?
    public init(kind: Kind = .paragraph, text: String, asset: String? = nil) {
        id = UUID(); self.kind = kind; self.text = text; self.asset = asset
    }
}

public struct Chapter: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var title: String
    public var blocks: [ReadingBlock]
    public var speechCount: Int
    public init(title: String, blocks: [ReadingBlock]) {
        self.title = title; self.blocks = blocks; self.speechCount = 0
        self.speechCount = SpeechSegment.make(from: self).count
    }
}

public struct ReadingPosition: Codable, Equatable, Sendable {
    public var chapter: Int
    public var segment: Int
    public init(chapter: Int = 0, segment: Int = 0) { self.chapter = chapter; self.segment = segment }
}

public struct Book: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var title: String
    public var author: String
    public var chapters: [Chapter]
    public var cover: String?
    public var importedAt = Date()
    public var lastOpened: Date?
    public var position = ReadingPosition()
    /// Offset in the current sentence's original audio. Optional for libraries
    /// saved by earlier versions, which resume at the sentence beginning.
    public var resumeSourceSeconds: Double?
    public var voiceID = "af_bella"
    public var speed: Float = 1
    public var bookmarks: [ReadingPosition] = []
    public var finished = false
    public init(title: String, author: String = "Personal library", chapters: [Chapter], cover: String? = nil) {
        self.title = title; self.author = author; self.chapters = chapters; self.cover = cover
    }
    public var wordCount: Int { chapters.reduce(0) { $0 + $1.blocks.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count } } }
    public var progress: Double {
        if finished { return 1 }
        let total = chapters.reduce(0) { $0 + $1.speechCount }
        guard total > 0 else { return 0 }
        let prior = chapters.prefix(max(0, min(position.chapter, chapters.count))).reduce(0) { $0 + $1.speechCount }
        return min(1, Double(prior + position.segment) / Double(total))
    }
    public static func == (lhs: Book, rhs: Book) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension ReadingPosition: Hashable {}

public struct SpeechSegment: Identifiable, Sendable {
    public var id: Int
    public var blockID: UUID
    public var text: String
    public var heading: Bool
    /// Exact source location, including repeated sentences and Unicode text.
    public var textRange: NSRange = NSRange(location: 0, length: 0)
    public static func make(from chapter: Chapter) -> [SpeechSegment] {
        var result: [SpeechSegment] = []
        for block in chapter.blocks where block.kind != .image {
            var searchStart = block.text.startIndex
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = block.text
            tokenizer.enumerateTokens(in: block.text.startIndex..<block.text.endIndex) { range, _ in
                // Bound generation latency and memory even for very long sentences.
                for piece in splitLong(String(block.text[range]), limit: 280) where !piece.isEmpty {
                    guard let source = block.text.range(of: piece, range: searchStart..<block.text.endIndex) else { continue }
                    result.append(SpeechSegment(id: result.count, blockID: block.id, text: piece, heading: block.kind == .heading, textRange: NSRange(source, in: block.text)))
                    searchStart = source.upperBound
                }
                return true
            }
        }
        return result
    }
    public static func splitLong(_ text: String, limit: Int) -> [String] {
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var pieces: [String] = []
        while rest.count > max(1, limit) {
            let end = rest.index(rest.startIndex, offsetBy: max(1, limit))
            let prefix = rest[..<end]
            let cut = prefix.lastIndex(where: { $0.isWhitespace || ",;:—".contains($0) }).map { rest.index(after: $0) } ?? end
            pieces.append(String(rest[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines))
            rest = String(rest[cut...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !rest.isEmpty { pieces.append(rest) }
        return pieces
    }
}

/// The book already owns the original text. Keep only the two most recently
/// used sets of sentences, normally the visible chapter and the preload cursor.
public struct SpeechSegmentCache: Sendable {
    private typealias Entry = (id: UUID, segments: [SpeechSegment])
    private var recent: Entry?
    private var other: Entry?
    public init() {}

    public mutating func segments(for chapter: Chapter) -> [SpeechSegment] {
        if let recent, recent.id == chapter.id { return recent.segments }
        let result: [SpeechSegment]
        if let other, other.id == chapter.id {
            result = other.segments
        } else {
            result = SpeechSegment.make(from: chapter)
        }
        other = recent
        recent = (chapter.id, result)
        return result
    }

    public mutating func removeAll() {
        recent = nil
        other = nil
    }
}

public struct Voice: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public var british: Bool { id.hasPrefix("b") }
    public var group: String { british ? "British English" : "American English" }
    public static let all: [Voice] = [
        .init(id: "af_heart", name: "Heart", detail: "Expressive · female"),
        .init(id: "af_bella", name: "Bella", detail: "Clear, warm · female"),
        .init(id: "af_nicole", name: "Nicole", detail: "Soft-spoken · female"),
        .init(id: "af_alloy", name: "Alloy", detail: "Calm · female"),
        .init(id: "af_aoede", name: "Aoede", detail: "Warm · female"),
        .init(id: "af_jessica", name: "Jessica", detail: "Friendly · female"),
        .init(id: "af_kore", name: "Kore", detail: "Warm · female"),
        .init(id: "af_nova", name: "Nova", detail: "Energetic · female"),
        .init(id: "af_river", name: "River", detail: "Measured · female"),
        .init(id: "af_sarah", name: "Sarah", detail: "Bright · female"),
        .init(id: "af_sky", name: "Sky", detail: "Light · female"),
        .init(id: "am_michael", name: "Michael", detail: "Warm · male"),
        .init(id: "am_adam", name: "Adam", detail: "Calm · male"),
        .init(id: "am_echo", name: "Echo", detail: "Deep · male"),
        .init(id: "am_eric", name: "Eric", detail: "Steady · male"),
        .init(id: "am_fenrir", name: "Fenrir", detail: "Measured · male"),
        .init(id: "am_liam", name: "Liam", detail: "Natural · male"),
        .init(id: "am_onyx", name: "Onyx", detail: "Rich · male"),
        .init(id: "am_puck", name: "Puck", detail: "Lively · male"),
        .init(id: "am_santa", name: "Santa", detail: "Full · male"),
        .init(id: "bf_alice", name: "Alice", detail: "Clear · female"),
        .init(id: "bf_emma", name: "Emma", detail: "Gentle · female"),
        .init(id: "bf_isabella", name: "Isabella", detail: "Expressive · female"),
        .init(id: "bf_lily", name: "Lily", detail: "Soft · female"),
        .init(id: "bm_daniel", name: "Daniel", detail: "Measured · male"),
        .init(id: "bm_fable", name: "Fable", detail: "Storytelling · male"),
        .init(id: "bm_george", name: "George", detail: "Warm · male"),
        .init(id: "bm_lewis", name: "Lewis", detail: "Natural · male")
    ]
}
