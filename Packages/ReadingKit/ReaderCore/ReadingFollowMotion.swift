import Foundation

/// Refresh-rate independent following at the display's maximum cadence.
public enum ReadingFollowMotion {
    public static func nextOffset(current: Double, target: Double, elapsed: Double, reduceMotion: Bool) -> Double {
        guard current.isFinite, target.isFinite else { return current }
        if reduceMotion { return target }
        let dt = min(0.05, max(0, elapsed))
        let delta = target - current
        let eased = delta * (1 - exp(-dt / 0.18))
        let limit = dt * 900
        return current + min(limit, max(-limit, eased))
    }
    public static func preferredRate(displayMaximum: Int) -> Int {
        max(30, displayMaximum)
    }
}
