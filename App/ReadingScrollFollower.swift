#if os(iOS)
import SwiftUI
import UIKit

/// Moves the existing native scroll view a little each display frame. The
/// target progresses through the spoken line instead of jumping to each line.
struct ReadingScrollFollower: UIViewRepresentable {
    let targetY: CGFloat
    let focusHeight: Double
    let enabled: Bool
    let reduceMotion: Bool
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let marker = UIView(); marker.isUserInteractionEnabled = false
        marker.backgroundColor = .clear; context.coordinator.marker = marker
        return marker
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        let driver = context.coordinator
        driver.targetY = targetY; driver.focusHeight = CGFloat(focusHeight)
        driver.reduceMotion = reduceMotion
        driver.setEnabled(enabled)
    }
    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) { coordinator.setEnabled(false) }
    final class Coordinator: NSObject {
        weak var marker: UIView?
        private weak var scroll: UIScrollView?
        private var display: CADisplayLink?
        private var lastTimestamp: CFTimeInterval = 0
        var targetY: CGFloat = 0
        var focusHeight: CGFloat = 0.5
        var reduceMotion = false
        func setEnabled(_ enabled: Bool) {
            if enabled && display == nil {
                let link = CADisplayLink(target: self, selector: #selector(step(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                link.add(to: .main, forMode: .common); display = link
            } else if !enabled {
                display?.invalidate(); display = nil; lastTimestamp = 0
            }
        }
        @objc private func step(_ link: CADisplayLink) {
            guard let marker, marker.window != nil else { return }
            if scroll == nil {
                var ancestor = marker.superview
                while let view = ancestor {
                    if let candidate = view as? UIScrollView, !(candidate is UITextView) { scroll = candidate; break }
                    ancestor = view.superview
                }
            }
            guard let scroll else { return }
            if scroll.isScrollEnabled && (scroll.isTracking || scroll.isDragging || scroll.isDecelerating) {
                lastTimestamp = link.timestamp; return
            }
            let dt = min(0.05, max(1.0 / 120, lastTimestamp > 0 ? link.timestamp - lastTimestamp : 1.0 / 60))
            lastTimestamp = link.timestamp
            let point = marker.convert(CGPoint(x: 0, y: targetY), to: scroll)
            let minimum = -scroll.adjustedContentInset.top
            let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            let desired = min(maximum, max(minimum, point.y - scroll.bounds.height * focusHeight))
            let delta = desired - scroll.contentOffset.y
            guard abs(delta) > 0.3 else { return }
            let eased = delta * CGFloat(1 - exp(-dt / 0.38))
            let limit = CGFloat(dt * 600)
            let move = reduceMotion ? delta : min(limit, max(-limit, eased))
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: scroll.contentOffset.y + move), animated: false)
        }
    }
}
#endif
