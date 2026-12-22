#if os(iOS)
import SwiftUI
import UIKit
import ReaderCore

@MainActor private final class ParagraphPresentation {
    let layout = ReadingLineLayout()
    weak var textView: NarratedTextView?
}

@MainActor struct NarratedParagraph: View {
    @EnvironmentObject private var store: ReaderStore
    let text: String
    let fontSize: CGFloat
    let appearance: ReaderAppearance
    let textColor: Color
    let heading: Bool
    let highlight: NSRange?
    let highlightColor: Color
    let focusCharacter: Int?
    var onWordTap: ((NSRange?) -> Void)? = nil
    var followSample: ((TimeInterval) -> ReadingSpeechSample?)? = nil
    var followAnchor = UUID()
    var followState: ReadingFollowState? = nil
    var following = false
    var highlightsFollowingWord = true
    var reduceMotion = false
    let onLine: (ReadingTextLine) -> Void
    @ViewState private var presentation = ParagraphPresentation()
    private var layout: ReadingLineLayout { presentation.layout }
    var body: some View {
        ParagraphRenderer(presentation: presentation, text: text, fontSize: fontSize, appearance: appearance, textColor: textColor, heading: heading,
                          highlight: highlight, highlightColor: highlightColor, focusCharacter: focusCharacter, onLine: onLine)
            .contentShape(Rectangle())
            .highPriorityGesture(SpatialTapGesture().onEnded { value in onWordTap?(layout.word(at: value.location)) }, including: onWordTap == nil ? .none : .all)
            .background(alignment: .topLeading) {
                if following, let followSample {
                    ReadingScrollFollower(layout: layout, sample: followSample, highlight: { presentation.textView?.setSpokenWord(highlightsFollowingWord ? $0 : nil) },
                                          anchor: followAnchor, state: followState,
                                          focusHeight: appearance.focusHeight, refreshRate: store.readingRefreshRate, reduceMotion: reduceMotion)
                        .frame(width: 1, height: 1).allowsHitTesting(false)
                }
            }
    }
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
                       highlight: highlight, color: UIColor(highlightColor), focus: focusCharacter)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NarratedTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        let size = uiView.readingLayout.setWidth(width)
        return CGSize(width: width, height: max(1, size.height))
    }
}

final class NarratedTextView: UITextView {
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
    private let wordLayer = CAShapeLayer()

    init(layout: ReadingLineLayout) {
        readingLayout = layout
        super.init(frame: .zero, textContainer: layout.container)
        backgroundColor = .clear
        isEditable = false; isSelectable = false; isScrollEnabled = false
        isUserInteractionEnabled = false
        textContainerInset = .zero; contentInset = .zero
        contentInsetAdjustmentBehavior = .never
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        // Drawing the selection separately leaves glyph layout and the source
        // text storage unchanged as narration advances.
        wordLayer.name = "Paper.SpokenWord"
        layer.insertSublayer(wordLayer, at: 0)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(text: String, fontSize: CGFloat, appearance: ReaderAppearance, textColor: UIColor, heading: Bool, highlight: NSRange?, color: UIColor, focus: Int?) {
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
            invalidateIntrinsicContentSize()
        }
        if changed || highlight != markedRange || markedColor?.isEqual(color) != true {
            markedRange = highlight; markedColor = color
            drawSpokenWord()
        }
        focusCharacter = focus
        if focus == nil { reported = nil }
        reportLine()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 40 { readingLayout.setWidth(bounds.width) }
        drawSpokenWord()
        reportLine()
    }
    func setSpokenWord(_ range: NSRange?) {
        guard range != markedRange else { return }
        markedRange = range
        drawSpokenWord()
    }
    private func drawSpokenWord() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        wordLayer.fillColor = markedColor?.cgColor
        guard let range = markedRange, range.location != NSNotFound, range.length > 0,
              NSMaxRange(range) <= readingLayout.storage.length, readingLayout.width > 40 else { wordLayer.path = nil; return }
        let glyphs = readingLayout.manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let path = UIBezierPath()
        readingLayout.manager.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: readingLayout.container) { rect, _ in
            path.append(UIBezierPath(roundedRect: rect, cornerRadius: 3))
        }
        wordLayer.path = path.cgPath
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
