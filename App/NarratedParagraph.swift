#if os(iOS)
import SwiftUI
import UIKit
import ReaderCore

@MainActor private final class ParagraphPresentation {
    // SwiftUI makes this object anew, for nothing, whenever it looks at the page.
    lazy var layout = ReadingLineLayout()
    weak var textView: NarratedTextView?
}

@MainActor struct NarratedParagraph: View {
    let text: String
    let fontSize: CGFloat
    let appearance: ReaderAppearance
    let textColor: Color
    let heading: Bool
    let highlight: NSRange?
    let highlightColor: Color
    let focusCharacter: Int?
    var onWordTap: ((NSRange?) -> Void)? = nil
    var followVoice: (() -> ((TimeInterval) -> ReadingSpeechSample?)?)? = nil
    var followState: ReadingFollowState? = nil
    var following = false
    var highlightsFollowingWord = true
    var refreshRate = ReadingRefreshRate.standard
    var turnsPages = false
    var reduceMotion = false
    let onLine: (ReadingTextLine) -> Void
    @ViewState private var presentation = ParagraphPresentation()
    private var layout: ReadingLineLayout { presentation.layout }
    var body: some View {
        ParagraphRenderer(presentation: presentation, text: text, fontSize: fontSize, appearance: appearance, textColor: textColor, heading: heading,
                          highlight: highlight, highlightColor: highlightColor, following: following, focusCharacter: focusCharacter, onLine: onLine)
            .contentShape(Rectangle())
            .highPriorityGesture(SpatialTapGesture().onEnded { value in onWordTap?(layout.word(at: value.location)) }, including: onWordTap == nil ? .none : .all)
            .background(alignment: .topLeading) {
                if following, let followVoice, let followState {
                    ReadingScrollFollower(layout: layout, voice: followVoice, paragraph: { presentation.textView }, marksWords: highlightsFollowingWord,
                                          state: followState, focusHeight: appearance.focusHeight, refreshRate: refreshRate,
                                          turnsPages: turnsPages, reduceMotion: reduceMotion)
                        .frame(width: 1, height: 1).allowsHitTesting(false)
                }
            }
    }
}

/// Every new paragraph the voice reaches rebuilds the page, and a long chapter
/// has hundreds. Those that are not being read change only with their look.
struct SettledParagraph<Content: View>: View, Equatable {
    struct Look: Equatable {
        let block: ReadingBlock
        let appearance: ReaderAppearance
        let color: Color
    }
    /// Nil for the paragraph being read, which always follows the page.
    let look: Look?
    @ViewBuilder let content: () -> Content
    nonisolated static func == (one: Self, other: Self) -> Bool { one.look != nil && one.look == other.look }
    var body: some View { content() }
}

private struct ParagraphRenderer: UIViewRepresentable {
    let presentation: ParagraphPresentation
    let text: String
    let fontSize: CGFloat
    let appearance: ReaderAppearance
    let textColor: Color
    let heading: Bool
    let highlight: NSRange?
    let highlightColor: Color
    let following: Bool
    let focusCharacter: Int?
    let onLine: (ReadingTextLine) -> Void

    func makeUIView(context: Context) -> NarratedTextView {
        let view = NarratedTextView(layout: presentation.layout)
        presentation.textView = view
        return view
    }
    func updateUIView(_ view: NarratedTextView, context: Context) {
        view.onLine = onLine
        view.configure(text: text, fontSize: fontSize, appearance: appearance, textColor: UIColor(textColor), heading: heading,
                       highlight: highlight, color: UIColor(highlightColor), following: following, focus: focusCharacter)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NarratedTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        let size = uiView.readingLayout.setWidth(width)
        return CGSize(width: width, height: max(1, size.height))
    }
}

/// Tells the paragraphs of one page which part of it is near the screen, so
/// that only those keep a bitmap. Looks again after half a screen of scrolling.
@MainActor final class ReadingPageWindow {
    private static var key: UInt8 = 0
    private weak var scroll: UIScrollView?
    private let paragraphs = NSHashTable<NarratedTextView>.weakObjects()
    private var observations: [NSKeyValueObservation] = []
    private var seen = CGRect.null
    private var contentSize = CGSize.zero
    private var held: CGRect?

    static func around(_ view: UIView) -> ReadingPageWindow? {
        var ancestor: UIView? = view
        while let current = ancestor, !(current is UIScrollView) { ancestor = current.superview }
        guard let scroll = ancestor as? UIScrollView else { return nil }
        if let page = objc_getAssociatedObject(scroll, &key) as? ReadingPageWindow { return page }
        let page = ReadingPageWindow(scroll)
        objc_setAssociatedObject(scroll, &key, page, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return page
    }
    private init(_ scroll: UIScrollView) {
        self.scroll = scroll
        observations = [
            scroll.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.scrolled() } },
            // Paragraphs move when the text above them changes its height.
            scroll.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.resized() } }
        ]
    }
    func add(_ paragraph: NarratedTextView) { paragraphs.add(paragraph) }
    func remove(_ paragraph: NarratedTextView) { paragraphs.remove(paragraph) }
    /// The part of the page to draw, in a paragraph's coordinates.
    func area(for paragraph: NarratedTextView) -> CGRect {
        guard let scroll else { return paragraph.bounds }
        return paragraph.convert(held ?? scroll.bounds.insetBy(dx: 0, dy: -scroll.bounds.height), from: scroll)
    }
    /// Draws a stretch of the page before it moves along it.
    func hold(from top: CGFloat, to bottom: CGFloat) {
        guard let bounds = scroll?.bounds else { return }
        let margin = bounds.height / 2
        held = CGRect(x: 0, y: top - margin, width: bounds.width, height: bottom - top + bounds.height + 2 * margin)
        refresh()
    }
    /// Everything within half a screen is drawn already.
    func release() { held = nil; seen = scroll?.bounds ?? .null }
    private func scrolled() {
        guard held == nil, let bounds = scroll?.bounds,
              bounds.size != seen.size || abs(bounds.minY - seen.minY) > bounds.height / 2 else { return }
        refresh()
    }
    private func resized() {
        // SwiftUI also sets the same size again on every step.
        guard let size = scroll?.contentSize, size != contentSize else { return }
        contentSize = size
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }
    private func refresh() {
        guard let scroll else { return }
        seen = scroll.bounds
        for paragraph in paragraphs.allObjects { paragraph.showText() }
    }
}

/// Draws its paragraph itself. A UITextView observes every step of the scroll
/// view around it, visible or not, so following the voice through a long
/// chapter used to cost more energy than the speech.
final class NarratedTextView: UIView {
    let readingLayout: ReadingLineLayout
    var onLine: ((ReadingTextLine) -> Void)?
    private var focusCharacter: Int?
    private var reported: ReadingTextLine?
    private var source = ""
    private var size: CGFloat = 0
    private var style = ReaderAppearance()
    private var foreground: UIColor?
    private var isHeading = false
    private var markedRange: NSRange?
    private var markedColor: UIColor?
    private var wordLayer: CAShapeLayer?
    private var page: ReadingPageWindow?
    private var tiles: [Int: Tile] = [:]

    /// A very long paragraph is drawn in parts, like a very long page.
    private final class Tile: UIView {
        static let height: CGFloat = 512
        let layout: ReadingLineLayout
        init(layout: ReadingLineLayout) {
            self.layout = layout
            super.init(frame: .zero)
            isOpaque = false; isUserInteractionEnabled = false; contentMode = .redraw
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        override func draw(_ rect: CGRect) {
            // Include neighboring lines whose strokes reach into this part.
            let glyphs = layout.manager.glyphRange(forBoundingRect: frame.insetBy(dx: 0, dy: -64), in: layout.container)
            let origin = CGPoint(x: 0, y: -frame.minY)
            layout.manager.drawBackground(forGlyphRange: glyphs, at: origin)
            layout.manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
        }
    }

    init(layout: ReadingLineLayout) {
        readingLayout = layout
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        page?.remove(self)
        page = window == nil ? nil : ReadingPageWindow.around(self)
        page?.add(self)
        setNeedsLayout()
    }
    func showText() {
        let near = bounds.intersection(page?.area(for: self) ?? bounds)
        let wanted = near.isEmpty ? 0..<0 : Int(near.minY / Tile.height)..<Int((near.maxY / Tile.height).rounded(.up))
        for (index, tile) in tiles where !wanted.contains(index) {
            tile.removeFromSuperview(); tiles[index] = nil
        }
        for index in wanted {
            let tile = tiles[index] ?? Tile(layout: readingLayout)
            let top = CGFloat(index) * Tile.height
            let frame = CGRect(x: 0, y: top, width: bounds.width, height: min(Tile.height, bounds.height - top))
            if tile.frame != frame { tile.frame = frame }
            if tiles[index] == nil { tiles[index] = tile; addSubview(tile) }
        }
    }

    func configure(text: String, fontSize: CGFloat, appearance: ReaderAppearance, textColor: UIColor, heading: Bool, highlight: NSRange?, color: UIColor, following: Bool, focus: Int?) {
        let changed = source != text || size != fontSize || style != appearance || foreground?.isEqual(textColor) != true || isHeading != heading
        if changed {
            source = text; size = fontSize; style = appearance; foreground = textColor; isHeading = heading
            var font = UIFont.systemFont(ofSize: fontSize, weight: heading ? .semibold : .regular)
            if appearance.fontName == "System Serif", let descriptor = font.fontDescriptor.withDesign(.serif) { font = UIFont(descriptor: descriptor, size: fontSize) }
            else if appearance.fontName == "System Rounded", let descriptor = font.fontDescriptor.withDesign(.rounded) { font = UIFont(descriptor: descriptor, size: fontSize) }
            else if !appearance.fontName.hasPrefix("System"), let custom = UIFont(name: appearance.fontName, size: fontSize) { font = custom }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = fontSize * CGFloat(appearance.lineHeight - 1)
            paragraph.firstLineHeadIndent = heading ? 0 : CGFloat(appearance.paragraphIndent)
            paragraph.hyphenationFactor = appearance.hyphenation ? 0.8 : 0
            switch appearance.alignment {
            case .leading: paragraph.alignment = .left
            case .justified: paragraph.alignment = heading ? .left : .justified
            case .center: paragraph.alignment = .center
            case .trailing: paragraph.alignment = .right
            }
            paragraph.lineBreakMode = .byWordWrapping
            readingLayout.storage.setAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraph, .kern: appearance.letterSpacing]))
            markedRange = nil; reported = nil
            accessibilityLabel = text
            for tile in tiles.values { tile.setNeedsDisplay() }
            invalidateIntrinsicContentSize()
        }
        // While the page follows the voice, its plan marks the words.
        let marked = following ? markedRange : highlight
        if changed || marked != markedRange || markedColor?.isEqual(color) != true {
            markedRange = marked; markedColor = color
            drawSpokenWord()
        }
        focusCharacter = focus
        if focus == nil { reported = nil }
        reportLine()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 40 { readingLayout.setWidth(bounds.width) }
        showText()
        drawSpokenWord()
        reportLine()
    }
    /// Marks each word at its time without waking the app in between.
    func follow(_ words: [(seconds: Double, value: NSRange?)], begin: CFTimeInterval, duration: Double) {
        stopFollowing()
        // Afterwards the last word stays marked.
        markedRange = words.last?.value ?? nil
        drawSpokenWord()
        guard words.count > 1 else { return }
        let wordLayer = self.wordLayer ?? makeWordLayer()
        let steps = CAKeyframeAnimation(keyPath: "path")
        steps.values = words.map { path(for: $0.value) ?? CGMutablePath() }
        steps.keyTimes = words.map { NSNumber(value: $0.seconds / duration) } + [1]
        steps.calculationMode = .discrete
        steps.beginTime = wordLayer.convertTime(begin, from: nil); steps.duration = duration
        wordLayer.add(steps, forKey: Self.followKey)
    }
    func stopFollowing() { wordLayer?.removeAnimation(forKey: Self.followKey) }
    private static let followKey = "Paper.Words"
    private func drawSpokenWord() {
        guard markedRange != nil || wordLayer != nil else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let wordLayer = self.wordLayer ?? makeWordLayer()
        wordLayer.fillColor = markedColor?.cgColor
        wordLayer.path = path(for: markedRange)
    }
    /// Drawing the selection separately leaves glyph layout and the source
    /// text storage unchanged as narration advances.
    private func makeWordLayer() -> CAShapeLayer {
        let below = CAShapeLayer(); below.name = "Paper.SpokenWord"
        layer.insertSublayer(below, at: 0); wordLayer = below
        return below
    }
    private func path(for range: NSRange?) -> CGPath? {
        guard let range, range.location != NSNotFound, range.length > 0,
              NSMaxRange(range) <= readingLayout.storage.length, readingLayout.width > 40 else { return nil }
        let glyphs = readingLayout.manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let path = UIBezierPath()
        readingLayout.manager.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: readingLayout.container) { rect, _ in
            path.append(UIBezierPath(roundedRect: rect, cornerRadius: 3))
        }
        return path.cgPath
    }
    private func reportLine() {
        guard bounds.width > 40, abs(readingLayout.width - bounds.width) < 1,
              let focusCharacter, let line = readingLayout.line(containing: focusCharacter), line != reported else { return }
        reported = line
        let callback = onLine
        // Geometry is delivered after this layout/update transaction, avoiding
        // a SwiftUI state mutation while TextKit is drawing the paragraph.
        DispatchQueue.main.async { callback?(line) }
    }
}
#endif
