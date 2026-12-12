#if os(iOS)
import SwiftUI
import UIKit
import ReaderCore

/// Samples the audio clock on the display link. The text layout and scrolling
/// stay native; SwiftUI no longer has to rebuild the page for every motion step.
struct ReadingScrollFollower: UIViewRepresentable {
    let layout: ReadingLineLayout
    let sample: () -> ReadingSpeechSample?
    let highlight: (NSRange?) -> Void
    let focusHeight: Double
    let reduceMotion: Bool
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let marker = UIView(); marker.isUserInteractionEnabled = false
        marker.backgroundColor = .clear; context.coordinator.marker = marker
        return marker
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        let driver = context.coordinator
        driver.layout = layout; driver.sample = sample; driver.highlight = highlight
        driver.cachedLine = nil
        driver.focusHeight = CGFloat(focusHeight); driver.reduceMotion = reduceMotion
        driver.start()
    }
    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) { coordinator.stop() }
    @MainActor final class Coordinator: NSObject {
        weak var marker: UIView?
        private weak var scroll: UIScrollView?
        private var display: CADisplayLink?
        private var lastTimestamp: CFTimeInterval = 0
        private var preferredRate = 0
        var layout: ReadingLineLayout?
        var sample: (() -> ReadingSpeechSample?)?
        var highlight: ((NSRange?) -> Void)?
        var cachedLine: ReadingTextLine?
        var focusHeight: CGFloat = 0.5
        var reduceMotion = false
        #if DEBUG
        private var probeStart: CFTimeInterval = 0
        private var probeFrames = 0
        private var probeLongestFrame: CFTimeInterval = 0
        private var probeWork: CFTimeInterval = 0
        #endif
        func start() {
            guard display == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(step(_:)))
            link.add(to: .main, forMode: .common); display = link
        }
        func stop() { display?.invalidate(); display = nil; lastTimestamp = 0 }
        @objc private func step(_ link: CADisplayLink) {
            #if DEBUG
            let workStart = CACurrentMediaTime()
            defer { if PlaybackSmoke.enabled { probeWork += CACurrentMediaTime() - workStart } }
            #endif
            guard let marker, let window = marker.window else { return }
            let rate = ReadingFollowMotion.preferredRate(displayMaximum: window.windowScene?.screen.maximumFramesPerSecond ?? 60)
            if preferredRate != rate {
                preferredRate = rate
                link.preferredFrameRateRange = CAFrameRateRange(minimum: Float(rate), maximum: Float(rate), preferred: Float(rate))
            }
            guard let layout, let sample = sample?() else { return }
            let character = sample.character
            highlight?(sample.word)
            if scroll == nil {
                var ancestor = marker.superview
                while let view = ancestor {
                    if let candidate = view as? UIScrollView, !(candidate is UITextView) { scroll = candidate; break }
                    ancestor = view.superview
                }
            }
            let index = max(0, Int(character))
            if cachedLine.map({ NSLocationInRange(index, $0.characters) }) != true { cachedLine = layout.line(containing: index) }
            guard let scroll, let line = cachedLine else { return }
            let dt = lastTimestamp > 0 ? link.timestamp - lastTimestamp : link.targetTimestamp - link.timestamp
            lastTimestamp = link.timestamp
            let progress = min(1, max(0, (character - Double(line.characters.location)) / Double(max(1, line.characters.length))))
            let localY = line.rect.minY + line.rect.height * progress
            let point = marker.convert(CGPoint(x: 0, y: localY), to: scroll)
            let minimum = -scroll.adjustedContentInset.top
            let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            let desired = min(maximum, max(minimum, point.y - scroll.bounds.height * focusHeight))
            let delta = desired - scroll.contentOffset.y
            #if DEBUG
            if PlaybackSmoke.enabled {
                if probeStart == 0 { probeStart = link.timestamp }
                probeFrames += 1
                probeLongestFrame = max(probeLongestFrame, dt)
                if link.timestamp - probeStart >= 1 {
                    print("PAPER_FOLLOW: observedHz=\(Int((Double(probeFrames) / (link.timestamp - probeStart)).rounded())), requestedHz=\(rate), longestFrameMs=\(Int(probeLongestFrame * 1000)), workMs=\(probeWork * 1000)")
                    probeFrames = 0; probeStart = link.timestamp; probeLongestFrame = 0; probeWork = 0
                }
            }
            #endif
            guard abs(delta) > 0.02 else { return }
            let next = ReadingFollowMotion.nextOffset(current: scroll.contentOffset.y, target: desired, elapsed: dt, reduceMotion: reduceMotion)
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: next), animated: false)
        }
    }
}
#endif
