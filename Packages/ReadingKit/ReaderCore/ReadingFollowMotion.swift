import Foundation

/// Refresh-rate independent following. Most reading uses 60 fps; larger
/// catch-up moves may use the display's faster supported refresh rate.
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
    public static func preferredRate(distance: Double, displayMaximum: Int, lowPower: Bool) -> Int {
        let maximum = max(30, displayMaximum)
        return min(maximum, lowPower || abs(distance) < 48 ? 60 : maximum)
    }
}
