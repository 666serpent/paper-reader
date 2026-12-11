import Foundation

/// A source word and its audible interval in the generated PCM timeline.
public struct WordTiming: Codable, Equatable, Sendable {
    public let location: Int
    public let length: Int
    public let start: TimeInterval
    public let end: TimeInterval
    public var range: NSRange { NSRange(location: location, length: length) }
    public init(location: Int, length: Int, start: TimeInterval, end: TimeInterval) {
        self.location = location; self.length = length; self.start = start; self.end = end
    }
}
