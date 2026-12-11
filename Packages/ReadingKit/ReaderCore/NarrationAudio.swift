import AVFoundation

/// One uninterrupted sample timeline. Buffers are scheduled before their turn,
/// so sentence transitions never wait for a player delegate or file decoder.
@MainActor public final class NarrationAudio {
    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    let timePitch = AVAudioUnitTimePitch()
    private let ambienceNode = AVAudioPlayerNode()
    private var ambienceBuffer: AVAudioPCMBuffer?
    private var ambienceScheduled = false
    nonisolated public static let sampleRate = 24_000.0
    nonisolated public static var format: AVAudioFormat {
        AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    }

    public init() {
        engine.attach(node)
        engine.attach(timePitch)
        engine.attach(ambienceNode)
        engine.connect(node, to: timePitch, format: Self.format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: Self.format)
        engine.connect(ambienceNode, to: engine.mainMixerNode, format: Self.format)
    }

    public var rate: Float {
        get { timePitch.rate }
        set { timePitch.rate = min(5, max(0.5, newValue)) }
    }
    public var isRunning: Bool { engine.isRunning }
    public var sampleTime: AVAudioFramePosition {
        guard let render = node.lastRenderTime, let time = node.playerTime(forNodeTime: render) else { return 0 }
        // Follow audible speech rather than frames waiting in the output device.
        let latency = timePitch.latency + engine.outputNode.presentationLatency
        return max(0, time.sampleTime - Int64(latency * Double(rate) * Self.sampleRate))
    }
    public func schedule(_ buffer: AVAudioPCMBuffer, at frame: AVAudioFramePosition, completion: @escaping @Sendable () -> Void) {
        node.scheduleBuffer(buffer, at: AVAudioTime(sampleTime: frame, atRate: Self.sampleRate), options: [], completionCallbackType: .dataPlayedBack) { _ in completion() }
    }
    public func play() throws {
        if !engine.isRunning { engine.prepare(); try engine.start() }
        node.play()
        startAmbience()
    }
    public func configureAmbience(_ buffer: AVAudioPCMBuffer?, volume: Float) {
        let wasPlaying = node.isPlaying || ambienceNode.isPlaying
        ambienceNode.stop(); ambienceScheduled = false; ambienceBuffer = buffer
        ambienceNode.volume = min(1, max(0, volume))
        if wasPlaying { startAmbience() }
    }
    public func setAmbienceVolume(_ value: Float) { ambienceNode.volume = min(1, max(0, value)) }
    private func startAmbience() {
        guard let ambienceBuffer else { return }
        if !ambienceScheduled { ambienceNode.scheduleBuffer(ambienceBuffer, at: nil, options: .loops); ambienceScheduled = true }
        ambienceNode.play()
    }
    public func previewAmbience() throws {
        if !engine.isRunning { engine.prepare(); try engine.start() }
        startAmbience()
    }
    public func pause() { node.pause(); ambienceNode.pause() }
    public func stop() { node.stop(); ambienceNode.stop(); ambienceScheduled = false; engine.stop(); engine.reset() }
}
