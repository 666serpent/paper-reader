import Foundation

public enum ReadingRefreshRate: Int, CaseIterable, Identifiable, Sendable {
    case standard = 60, proMotion = 120
    public var id: Int { rawValue }
    public var title: String { "\(rawValue) Hz" }
}

public struct ReadingScreenPolicy: Sendable {
    public let followsPlayback: Bool
    public let staysAwake: Bool

    /// Only visible narration needs to be followed. Allowing Auto-Lock
    /// should never disable scrolling while the user is still reading.
    /// Without background listening a locked screen would end the narration.
    public init(keepAwake: Bool, backgroundListening: Bool = true, readerVisible: Bool, sceneActive: Bool,
                playing: Bool, preparing: Bool, menuPresented: Bool) {
        followsPlayback = readerVisible && sceneActive && playing && !preparing && !menuPresented
        staysAwake = (keepAwake || !backgroundListening) && followsPlayback
    }
}

/// Refresh-rate independent following.
public enum ReadingFollowMotion {
    /// Follow the timed trajectory directly. Only initial positioning, a seek
    /// or a paragraph change needs a finite ease; no perpetual trailing spring.
    public struct Transition {
        private var anchor: UUID?
        private var lastTarget: Double?
        private var correction = 0.0
        private var age = 0.0
        public init() {}
        public mutating func offset(current: Double, target: Double, elapsed: Double, anchor: UUID, reduceMotion: Bool) -> Double {
            guard current.isFinite, target.isFinite else { return current }
            if self.anchor != anchor || lastTarget.map({ abs(target - $0) > 32 }) == true {
                correction = current - target; age = 0
            }
            self.anchor = anchor; lastTarget = target
            if reduceMotion { correction = 0; return target }
            age += min(0.25, max(0, elapsed))
            let t = min(1, age / 0.22)
            let remaining = 1 - t * t * (3 - 2 * t)
            return target + correction * remaining
        }
    }
    public static func preferredRate(displayMaximum: Int, selection: ReadingRefreshRate = .proMotion) -> Int {
        min(max(1, displayMaximum), selection.rawValue)
    }
}

/// The next seconds of following the voice, worked out in one go: the page's
/// offset in whole pixels and the spoken words, each with the time it changes.
public struct ReadingFollowPlan {
    public struct Target {
        public var offset: Double
        public var word: NSRange?
        public init(offset: Double, word: NSRange?) { self.offset = offset; self.word = word }
    }
    public private(set) var offsets: [(seconds: Double, value: Double)] = []
    public private(set) var words: [(seconds: Double, value: NSRange?)] = []
    public private(set) var seconds = 0.0
    private static let step = 1.0 / 240

    /// - Parameters:
    ///   - travel: the farthest the page moves in one plan, so that the text
    ///     along the way can be drawn beforehand
    ///   - target: where the page belongs so many seconds from now, or nil when
    ///     that is not known yet
    public init?(from start: Double, scale: Double, limit: Double, travel: Double, reduceMotion: Bool, target: (_ seconds: Double) -> Target?) {
        guard start.isFinite, scale > 0, let first = target(0), first.offset.isFinite else { return nil }
        // Coming from far away, show only the last part of the way.
        var offset = min(first.offset + travel, max(first.offset - travel, start))
        var transition = ReadingFollowMotion.Transition()
        let anchor = UUID()
        for tick in 0..<max(1, Int(limit / Self.step)) {
            let time = Double(tick) * Self.step
            guard let next = tick == 0 ? first : target(time), next.offset.isFinite else { break }
            offset = transition.offset(current: offset, target: next.offset, elapsed: tick == 0 ? 0 : Self.step, anchor: anchor, reduceMotion: reduceMotion)
            let pixel = (offset * scale).rounded() / scale
            if offsets.last?.value != pixel {
                guard offsets.isEmpty || abs(pixel - first.offset) <= travel + 1 else { break }
                offsets.append((time, pixel))
            }
            if words.isEmpty || words[words.count - 1].value != next.word { words.append((time, next.word)) }
            seconds = time + Self.step
        }
    }
}

/// The still page of the ultra saver. It turns when the voice reaches a line
/// near its end and keeps a little of the text before that line in view.
public enum ReadingPageTurn {
    public static func offset(top: Double, bottom: Double, page: Double, height: Double) -> Double {
        if top >= page + height * 0.08, bottom <= page + height * 0.9 { return page }
        return top - height * 0.14
    }
}

public struct ReadingTimedWord: Sendable {
    public let range: NSRange
    public let start: Double
    public let end: Double
    public init(range: NSRange, start: Double, end: Double) { self.range = range; self.start = start; self.end = end }
}

public enum ReadingLinePace {
    /// Pace across a visual line's audible interval, rather than speeding up
    /// and stopping separately for every short/long word and intervening gap.
    public static func character(at seconds: Double, line: NSRange, words: [ReadingTimedWord], sourceOffset: Int, fallback: Double) -> Double {
        var first: (time: Double, character: Double)?
        var last: (time: Double, character: Double)?
        for word in words where word.range.length > 0 && word.end > word.start {
            let range = NSRange(location: word.range.location + sourceOffset, length: word.range.length)
            let intersection = NSIntersectionRange(line, range)
            guard intersection.length > 0 else { continue }
            let duration = word.end - word.start
            let start = word.start + duration * Double(intersection.location - range.location) / Double(range.length)
            let end = word.start + duration * Double(NSMaxRange(intersection) - range.location) / Double(range.length)
            if first == nil { first = (start, Double(intersection.location)) }
            last = (end, Double(NSMaxRange(intersection)))
        }
        guard let first, let last, last.time > first.time, seconds.isFinite else { return fallback }
        let progress = min(1, max(0, (seconds - first.time) / (last.time - first.time)))
        return first.character + (last.character - first.character) * progress
    }
}
