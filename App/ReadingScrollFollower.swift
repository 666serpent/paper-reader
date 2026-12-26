#if os(iOS)
import SwiftUI
import UIKit
import ReaderCore

/// Shared by the paragraphs of a page: the one being read moves it.
@MainActor final class ReadingFollowState {
    fileprivate weak var owner: ReadingScrollFollower.Coordinator?
    private weak var scroll: UIScrollView?
    private var pages: [(from: CFTimeInterval, offset: Double)] = []
    private static let key = "Paper.Follow"

    /// Where the still page of the ultra saver is, or is turning to.
    fileprivate func page(at time: CFTimeInterval) -> Double? { pages.last { $0.from <= time }?.offset }
    /// Where the reader sees the page.
    fileprivate func offset(of scroll: UIScrollView) -> Double {
        let moving = scroll.layer.animation(forKey: Self.key) != nil
        return moving ? scroll.layer.presentation()?.bounds.origin.y ?? scroll.contentOffset.y : scroll.contentOffset.y
    }
    fileprivate func play(_ plan: ReadingFollowPlan, pages: [(from: CFTimeInterval, offset: Double)], on scroll: UIScrollView, begin: CFTimeInterval, frames: Int) {
        self.scroll = scroll; self.pages = pages
        guard let end = plan.offsets.last?.value else { return }
        let way = plan.offsets.map(\.value)
        ReadingPageWindow.around(scroll)?.hold(from: way.min() ?? end, to: way.max() ?? end)
        move(scroll, to: end)
        guard way.count > 1 else { scroll.layer.removeAnimation(forKey: Self.key); return }
        let steps = CAKeyframeAnimation(keyPath: "bounds.origin.y")
        steps.values = way
        steps.keyTimes = plan.offsets.map { NSNumber(value: $0.seconds / plan.seconds) } + [1]
        steps.calculationMode = .discrete
        steps.beginTime = scroll.layer.convertTime(begin, from: nil); steps.duration = plan.seconds
        // A preference. iOS may lower the rate for system or user policies.
        steps.preferredFrameRateRange = CAFrameRateRange(minimum: Float(min(30, frames)), maximum: Float(frames), preferred: Float(frames))
        scroll.layer.add(steps, forKey: Self.key)
    }
    /// Leaves the page where the reader sees it now.
    fileprivate func stop() {
        guard let scroll else { return }
        let shown = offset(of: scroll)
        scroll.layer.removeAnimation(forKey: Self.key)
        move(scroll, to: shown)
        ReadingPageWindow.around(scroll)?.release()
        self.scroll = nil; pages = []
    }
    private func move(_ scroll: UIScrollView, to offset: Double) {
        guard abs(scroll.contentOffset.y - offset) > 0.01 else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: offset), animated: false)
    }
}

/// Keeps the spoken line in its place. Every few seconds it works out the page's
/// next steps and the words to mark, and hands them to Core Animation. The app
/// used to wake for every frame instead, which kept the processor busy.
struct ReadingScrollFollower: UIViewRepresentable {
    let layout: ReadingLineLayout
    let voice: () -> ((TimeInterval) -> ReadingSpeechSample?)?
    let paragraph: () -> NarratedTextView?
    let marksWords: Bool
    let state: ReadingFollowState
    let focusHeight: Double
    let refreshRate: ReadingRefreshRate
    let turnsPages: Bool
    let reduceMotion: Bool
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let marker = UIView(); marker.isUserInteractionEnabled = false
        marker.backgroundColor = .clear; context.coordinator.marker = marker
        return marker
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.follower = self
        state.owner = context.coordinator
        // The page has its final layout only after this update.
        context.coordinator.planAgain(after: 0)
    }
    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor final class Coordinator: NSObject {
        weak var marker: UIView?
        var follower: ReadingScrollFollower?
        private var timer: Timer?

        func stop() {
            timer?.invalidate(); timer = nil
            follower?.paragraph()?.stopFollowing()
            if follower?.state.owner === self { follower?.state.owner = nil; follower?.state.stop() }
            follower = nil
        }
        func planAgain(after seconds: Double) {
            timer?.invalidate()
            let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.plan() } }
            next.tolerance = min(0.25, seconds / 20)
            RunLoop.main.add(next, forMode: .common); timer = next
        }
        private func plan() {
            guard let follower else { return }
            var ancestor = marker?.superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            // The page may not be on screen yet, or the audio clock not running.
            guard let marker, let scroll = ancestor as? UIScrollView, let window = marker.window,
                  let paragraph = follower.paragraph(), let voice = follower.voice() else { planAgain(after: 0.05); return }
            let begin = CACurrentMediaTime(), height = scroll.bounds.height
            let origin = marker.convert(CGPoint.zero, to: scroll).y
            let minimum = -scroll.adjustedContentInset.top
            let maximum = max(minimum, scroll.contentSize.height - height + scroll.adjustedContentInset.bottom)
            let shown = follower.state.offset(of: scroll)
            var pages = [(from: begin, offset: follower.state.page(at: begin) ?? shown)]
            var line: ReadingTextLine?
            let plan = ReadingFollowPlan(from: shown, scale: max(1, window.screen.scale), limit: 10,
                                         travel: follower.turnsPages ? height : height / 2, reduceMotion: follower.reduceMotion) { seconds in
                guard let sample = voice(seconds) else { return nil }
                let index = max(0, Int(sample.character))
                if line.map({ NSLocationInRange(index, $0.characters) }) != true { line = follower.layout.line(containing: index) }
                guard let line else { return nil }
                var page: Double
                if follower.turnsPages {
                    let last = pages[pages.count - 1].offset
                    page = ReadingPageTurn.offset(top: origin + line.rect.minY, bottom: origin + line.rect.maxY, page: last, height: height)
                    if page != last { pages.append((begin + seconds, page)) }
                } else {
                    let paced = ReadingLinePace.character(at: sample.seconds, line: line.characters, words: sample.timedWords, sourceOffset: sample.sourceOffset, fallback: sample.character)
                    let progress = min(1, max(0, (paced - Double(line.characters.location)) / Double(max(1, line.characters.length))))
                    page = origin + line.rect.minY + line.rect.height * progress - height * follower.focusHeight
                }
                page = min(maximum, max(minimum, page))
                return .init(offset: page, word: follower.marksWords ? sample.word : nil)
            }
            guard let plan else { planAgain(after: 0.05); return }
            #if DEBUG
            if PlaybackSmoke.enabled { print("PAPER_FOLLOW: seconds=\(plan.seconds), steps=\(plan.offsets.count), words=\(plan.words.count), planningMs=\((CACurrentMediaTime() - begin) * 1000)") }
            #endif
            let frames = ReadingFollowMotion.preferredRate(displayMaximum: window.windowScene?.screen.maximumFramesPerSecond ?? 60, selection: follower.refreshRate)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            follower.state.play(plan, pages: pages, on: scroll, begin: begin, frames: frames)
            paragraph.follow(plan.words, begin: begin, duration: plan.seconds)
            CATransaction.commit()
            // In good time, except where the paragraph or the prepared speech ends.
            planAgain(after: max(0.05, plan.seconds > 1 ? plan.seconds - 0.5 : plan.seconds / 2))
        }
    }
}
#endif
