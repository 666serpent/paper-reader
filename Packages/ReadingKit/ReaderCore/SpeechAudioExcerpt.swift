import AVFoundation

/// Cuts cached original PCM at a known speech timestamp, without resynthesis.
public enum SpeechAudioExcerpt {
    public static func cut(_ source: AVAudioPCMBuffer, from seconds: Double) -> (buffer: AVAudioPCMBuffer, offset: Double) {
        let length = Int(source.frameLength)
        guard length > 0, seconds.isFinite, seconds > 0 else { return (source, 0) }
        let frames = min(length - 1, max(0, Int(min(seconds * source.format.sampleRate, Double(length - 1)))))
        guard frames > 0, !source.format.isInterleaved, let data = source.floatChannelData,
              let result = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: AVAudioFrameCount(length - frames)) else { return (source, 0) }
        result.frameLength = result.frameCapacity
        for channel in 0..<Int(source.format.channelCount) {
            result.floatChannelData![channel].update(from: data[channel] + frames, count: length - frames)
        }
        return (result, Double(frames) / source.format.sampleRate)
    }
}
