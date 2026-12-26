import Foundation
import NaturalLanguage
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

public struct ReadingTextLine: Equatable {
    public let characters: NSRange
    public let rect: CGRect
}

public enum ReadingReturnDirection: Equatable, Sendable { case up, down }

public enum ReadingViewport {
    public static func returnDirection(lineMidY: Double, height: Double, bottomObstruction: Double) -> ReadingReturnDirection? {
        guard lineMidY.isFinite, height.isFinite, height > 0, bottomObstruction.isFinite else { return nil }
        let visibleBottom = max(0, height - max(0, bottomObstruction))
        if lineMidY < 0 { return .up }
        if lineMidY > visibleBottom { return .down }
        return nil
    }
    /// Center the destination in the space above the paused player panel.
    public static func returnAnchor(height: Double, bottomObstruction: Double) -> Double {
        guard height.isFinite, height > 0, bottomObstruction.isFinite else { return 0.5 }
        return min(0.5, max(0, (height - max(0, bottomObstruction)) / height * 0.5))
    }
}

/// The same TextKit layout is used for drawing the paragraph and locating its
/// spoken line. No character-width or word-count approximation is involved.
@MainActor public final class ReadingLineLayout {
    public let storage = NSTextStorage()
    public let manager = NSLayoutManager()
    public let container: NSTextContainer
    public private(set) var width: CGFloat = 0
    public init() {
        #if canImport(UIKit)
        container = NSTextContainer(size: CGSize(width: 1, height: CGFloat.greatestFiniteMagnitude))
        #else
        container = NSTextContainer(containerSize: CGSize(width: 1, height: CGFloat.greatestFiniteMagnitude))
        #endif
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        manager.addTextContainer(container)
        // As in a text view. Without this TextKit is twenty times slower.
        manager.allowsNonContiguousLayout = true
        storage.addLayoutManager(manager)
    }
    @discardableResult public func setWidth(_ value: CGFloat) -> CGSize {
        let newWidth = max(1, value)
        if width != newWidth {
            width = newWidth
            #if canImport(UIKit)
            container.size = CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            #else
            container.containerSize = CGSize(width: width, height: CGFloat.greatestFiniteMagnitude)
            #endif
        }
        manager.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(manager.usedRect(for: container).maxY))
    }
    public func line(containing character: Int) -> ReadingTextLine? {
        guard storage.length > 0 else { return nil }
        manager.ensureLayout(for: container)
        let glyph = manager.glyphIndexForCharacter(at: min(storage.length - 1, max(0, character)))
        guard glyph < manager.numberOfGlyphs else { return nil }
        var glyphs = NSRange()
        let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphs)
        let characters = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        return ReadingTextLine(characters: characters, rect: rect)
    }
    /// TextKit hit-testing follows actual glyphs, including custom fonts,
    /// justification, wrapped lines and UTF-16 offsets used by speech timings.
    public func word(at point: CGPoint) -> NSRange? {
        guard storage.length > 0, width > 0, point.x >= 0, point.x < width, point.y >= 0 else { return nil }
        manager.ensureLayout(for: container)
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < manager.numberOfGlyphs else { return nil }
        let rect = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard rect.contains(point) else { return nil }
        let character = manager.characterIndexForGlyph(at: glyph)
        let text = storage.string
        let tokenizer = NLTokenizer(unit: .word); tokenizer.string = text
        var result: NSRange?
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let source = NSRange(range, in: text)
            if NSLocationInRange(character, source), text[range].contains(where: { $0.isLetter || $0.isNumber }) {
                result = source; return false
            }
            return source.location <= character
        }
        return result
    }
}
