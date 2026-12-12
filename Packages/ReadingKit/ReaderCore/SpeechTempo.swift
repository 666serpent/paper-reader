import AVFoundation
import CSonic

/// Pitch-synchronous speech tempo processing. Work happens before scheduling,
/// never in an audio render callback. Cached Kokoro PCM remains unchanged.
enum SpeechTempo {
    static func samples(_ input: [Float], rate: Float) throws -> [Float] {
        guard !input.isEmpty else { return [] }
        guard input.allSatisfy(\.isFinite) else { throw failure() }
        let speed = min(5, max(0.5, rate.isFinite ? rate : 1))
        if abs(speed - 1) < 0.0001 { return input }
        guard let stream = sonicCreateStream(24_000, 1) else { throw failure() }
        defer { sonicDestroyStream(stream) }
        sonicSetSpeed(stream, speed)
        sonicSetPitch(stream, 1)
        sonicSetRate(stream, 1)
        sonicSetQuality(stream, 1)
        let written = input.withUnsafeBufferPointer { sonicWriteFloatToStream(stream, $0.baseAddress, Int32($0.count)) }
        guard written != 0, sonicFlushStream(stream) != 0 else { throw failure() }
        let count = Int(sonicSamplesAvailable(stream))
        guard count > 0 else { throw failure() }
        var result = [Float](repeating: 0, count: count)
        let read = result.withUnsafeMutableBufferPointer { sonicReadFloatFromStream(stream, $0.baseAddress, Int32($0.count)) }
        result.removeLast(result.count - Int(read))
        guard !result.isEmpty, result.allSatisfy(\.isFinite) else { throw failure() }
        return result
    }
    static func buffer(_ source: AVAudioPCMBuffer, offset: Int, rate: Float) throws -> AVAudioPCMBuffer {
        guard let data = source.floatChannelData?[0] else { throw failure() }
        let count = Int(source.frameLength), skip = min(count, max(0, offset))
        let input = Array(UnsafeBufferPointer(start: data + skip, count: count - skip))
        let output = try samples(input, rate: rate)
        guard !output.isEmpty, let pcm = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: AVAudioFrameCount(output.count)) else { throw failure() }
        pcm.frameLength = pcm.frameCapacity
        output.withUnsafeBufferPointer { pcm.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        return pcm
    }
    private static func failure() -> NSError {
        NSError(domain: "Paper.SpeechTempo", code: 1, userInfo: [NSLocalizedDescriptionKey: "Speech speed could not be prepared. Try resuming playback."])
    }
}
