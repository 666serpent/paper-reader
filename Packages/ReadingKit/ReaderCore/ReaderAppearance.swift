import Foundation

public enum ReadingAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case leading, justified, center, trailing
    public var id: String { rawValue }
    public var title: String {
        switch self { case .leading: return "Left"; case .justified: return "Justified"; case .center: return "Center"; case .trailing: return "Right" }
    }
}

public struct ReaderAppearance: Codable, Equatable, Sendable {
    public var fontName = "System Serif"
    public var fontSize: Double = 18
    public var alignment: ReadingAlignment = .leading
    public var lineHeight: Double = 1.45
    public var paragraphSpacing: Double = 8
    public var letterSpacing: Double = 0
    public var margins: Double = 24
    public var paragraphIndent: Double = 0
    public var hyphenation = true
    public var focusHeight: Double = 0.5
    public var themeID = "System"
    public init() {}
    public func validated() -> Self {
        var value = self
        func bounded(_ n: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double { n.isFinite ? min(range.upperBound, max(range.lowerBound, n)) : fallback }
        value.fontSize = bounded(fontSize, 10...42, 18)
        value.lineHeight = bounded(lineHeight, 1...2.2, 1.45)
        value.paragraphSpacing = bounded(paragraphSpacing, 0...48, 8)
        value.letterSpacing = bounded(letterSpacing, -0.5...3, 0)
        value.margins = bounded(margins, 8...64, 24)
        value.paragraphIndent = bounded(paragraphIndent, 0...48, 0)
        value.focusHeight = bounded(focusHeight, 0.2...0.8, 0.5)
        return value
    }
}

public struct ReaderTheme: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var background: String
    public var text: String
    public var highlight: String
    public var dark: Bool
    public init(id: String = UUID().uuidString, name: String, background: String, text: String, highlight: String = "B8B8B8", dark: Bool) {
        self.id = id; self.name = name; self.background = background; self.text = text; self.highlight = highlight; self.dark = dark
    }
    public static let builtins: [Self] = [
        .init(id: "Light", name: "Paper", background: "FAF9F6", text: "202020", dark: false),
        .init(id: "Sepia", name: "Sepia", background: "F1E8D5", text: "3B3328", highlight: "D4C19D", dark: false),
        .init(id: "Dark", name: "Dusk", background: "242424", text: "E9E7E1", dark: true),
        .init(id: "Black", name: "Black", background: "000000", text: "E8E8E8", dark: true)
    ]
    /// Dark pixels of an OLED screen need next to no power.
    public static let ultraSaver = Self(id: "UltraSaver", name: "Ultra battery saver", background: "000000", text: "A0A0A0", dark: true)
}

/// A frozen estimate covers every remaining sentence. Rendering more audio does
/// not move its WPM/ETA; only position or selected playback speed changes it.
public struct BookPaceSnapshot: Codable, Equatable, Sendable {
    public let voice: String
    public let sourceWordsPerMinute: Double
    public let measuredWords: Int
    public init(voice: String, words: Int, sourceSeconds: Double) {
        self.voice = voice; measuredWords = words
        sourceWordsPerMinute = sourceSeconds > 0 && sourceSeconds.isFinite ? Double(words) * 60 / sourceSeconds : 180
    }
    public func estimate(remainingWords: Double, speed: Float, finished: Bool) -> ListeningEstimate {
        let rate = Double(min(5, max(0.5, speed)))
        let pace = max(1, sourceWordsPerMinute)
        return ListeningEstimate(wordsPerMinute: Int((pace * rate).rounded()), remainingSeconds: finished ? 0 : max(0, remainingWords) / pace * 60 / rate, measured: measuredWords > 0)
    }
}
