import AVFoundation
import Foundation
import Darwin

/// Gap-free playback of speech processed with a pitch-synchronous tempo engine.
/// Public frame positions stay in original 24 kHz source audio, including after
/// a live speed change, so word highlighting and progress keep the same clock.
@MainActor public final class NarrationAudio {
    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    private let ambienceNode = AVAudioPlayerNode()
    private var ambienceBuffer: AVAudioPCMBuffer?
    private var ambienceScheduled = false
    private let conversionQueue = DispatchQueue(label: "Paper.SpeechTempo", qos: .utility)
    private var generation = Generation()
    private var requests: [Request] = []
    private var timeline: [Span] = []
    private var outputCursor: Int64 = 0
    private var resumeFrame: Int64 = 0
    /// The render clock ends with the engine, whether it was paused here or
    /// stopped by the system. This is the last frame it reported.
    private var heardFrame: Int64 = 0
    private var wantsPlayback = false
    private var selectedRate: Float = 1
    // Native offline tests may opt into the production dispatch path too.
    var synchronousOfflineProcessing = true
    public var onError: ((Error) -> Void)?
    nonisolated public static let sampleRate = 24_000.0
    nonisolated public static var format: AVAudioFormat {
        AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    }
    private final class Generation: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
        func cancel() { lock.lock(); value = true; lock.unlock() }
    }
    private struct Request: @unchecked Sendable {
        let id = UUID()
        let buffer: AVAudioPCMBuffer
        let start: Int64
        let completion: @Sendable () -> Void
        var end: Int64 { start + Int64(buffer.frameLength) }
    }
    private struct Span {
        let sourceStart: Int64
        let sourceEnd: Int64
        let outputStart: Int64
        let outputEnd: Int64
        func sourceFrame(at output: Int64) -> Int64 {
            let fraction = Double(min(outputEnd, max(outputStart, output)) - outputStart) / Double(max(1, outputEnd - outputStart))
            return sourceStart + Int64(fraction * Double(sourceEnd - sourceStart))
        }
    }
    public init() {
        engine.attach(node)
        engine.attach(ambienceNode)
        engine.connect(node, to: engine.mainMixerNode, format: Self.format)
        engine.connect(ambienceNode, to: engine.mainMixerNode, format: Self.format)
    }
    public var rate: Float {
        get { selectedRate }
        set {
            let next = min(5, max(0.5, newValue.isFinite ? newValue : 1))
            guard next != selectedRate else { return }
            let source = sampleTime
            selectedRate = next
            guard !requests.isEmpty else { return }
            // Reprocess only unplayed source PCM. Stale conversions and node
            // completions cannot advance the new timeline.
            generation.cancel(); generation = Generation()
            node.stop(); outputCursor = 0; timeline.removeAll(); resumeFrame = source; heardFrame = source
            let finished = requests.filter { $0.end <= source }
            requests.removeAll { $0.end <= source }
            for request in requests { convert(request, from: source) }
            // A speed change can beat a queued dataPlayedBack callback at EOF.
            // Complete those requests once rather than leaving the book playing.
            for request in finished { request.completion() }
        }
    }
    public var isRunning: Bool { engine.isRunning }
    public var sampleTime: AVAudioFramePosition {
        guard let render = node.lastRenderTime,
              render.isSampleTimeValid || render.isHostTimeValid,
              let time = node.playerTime(forNodeTime: render) else { return heardFrame }
        let latency = engine.isInManualRenderingMode ? 0 : engine.outputNode.presentationLatency
        let output = max(0, time.sampleTime - Int64(latency * Self.sampleRate))
        heardFrame = timeline.first { output < $0.outputEnd }?.sourceFrame(at: output) ?? timeline.last?.sourceEnd ?? resumeFrame
        return heardFrame
    }
    /// Display-only projection from the last audio render quantum to the next
    /// presentation frame. Audible accounting and pause/resume use sampleTime.
    public func presentationSampleTime(after seconds: Double) -> AVAudioFramePosition {
        guard node.isPlaying, engine.isRunning, !engine.isInManualRenderingMode,
              let render = node.lastRenderTime, render.isHostTimeValid, render.isSampleTimeValid,
              let time = node.playerTime(forNodeTime: render), time.isSampleTimeValid else { return sampleTime }
        let elapsed = AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: render.hostTime)
        let lookAhead = seconds.isFinite ? min(0.05, max(0, seconds)) : 0
        // One render quantum, which the audio session may lengthen, plus a frame.
        let advance = min(0.12, max(0, elapsed + lookAhead))
        let output = max(0, time.sampleTime + Int64(advance * Self.sampleRate) - Int64(engine.outputNode.presentationLatency * Self.sampleRate))
        if let span = timeline.first(where: { output < $0.outputEnd }) { return span.sourceFrame(at: output) }
        return timeline.last?.sourceEnd ?? resumeFrame
    }
    public func schedule(_ buffer: AVAudioPCMBuffer, at frame: AVAudioFramePosition, completion: @escaping @Sendable () -> Void) {
        let request = Request(buffer: buffer, start: frame, completion: completion)
        requests.append(request)
        convert(request, from: resumeFrame)
    }
    private func convert(_ request: Request, from source: Int64) {
        let offset = Int(max(0, source - request.start))
        guard offset < request.buffer.frameLength else { return }
        let token = generation, speed = selectedRate
        // Offline native tests render synchronously. Production conversion is
        // serialized off the UI thread, separate from Core ML inference.
        if engine.isInManualRenderingMode && synchronousOfflineProcessing {
            do { accept(try SpeechTempo.buffer(request.buffer, offset: offset, rate: speed), request: request, offset: offset, token: token) }
            catch { onError?(error) }
            return
        }
        // Only the sentence heard next is urgent. The rest can take the slower,
        // more efficient cores.
        conversionQueue.async(qos: request.start <= source ? .userInitiated : .utility, flags: .enforceQoS) { [weak self] in
            guard !token.cancelled else { return }
            do {
                let buffer = try SpeechTempo.buffer(request.buffer, offset: offset, rate: speed)
                DispatchQueue.main.async {
                    self?.accept(buffer, request: request, offset: offset, token: token)
                }
            } catch {
                DispatchQueue.main.async { guard !token.cancelled else { return }; self?.onError?(error) }
            }
        }
    }
    private func accept(_ buffer: AVAudioPCMBuffer, request: Request, offset: Int, token: Generation) {
        guard token === generation, !token.cancelled else { return }
        let start = outputCursor
        outputCursor += Int64(buffer.frameLength)
        timeline.append(Span(sourceStart: request.start + Int64(offset), sourceEnd: request.end, outputStart: start, outputEnd: outputCursor))
        node.scheduleBuffer(buffer, at: AVAudioTime(sampleTime: start, atRate: Self.sampleRate), options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, token === self.generation, !token.cancelled else { return }
                self.requests.removeAll { $0.id == request.id }
                // Keep the latest completed span for a stable clock at the tail.
                self.timeline.removeAll { $0.outputEnd < start }
                request.completion()
            }
        }
        if wantsPlayback && !node.isPlaying { node.play() }
    }
    public func play() throws {
        if !engine.isRunning { engine.prepare(); try engine.start() }
        wantsPlayback = true
        if !timeline.isEmpty { node.play() }
        startAmbience()
    }
    public func configureAmbience(_ buffer: AVAudioPCMBuffer?, volume: Float) {
        let wasPlaying = wantsPlayback || ambienceNode.isPlaying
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
    /// Also stops the audio hardware, which otherwise keeps rendering silence.
    /// Scheduled speech stays in place for the next play.
    public func pause() {
        _ = sampleTime
        wantsPlayback = false; node.pause(); ambienceNode.pause(); engine.pause()
    }
    public func stop() {
        wantsPlayback = false; generation.cancel(); generation = Generation()
        node.stop(); requests.removeAll(); timeline.removeAll(); outputCursor = 0; resumeFrame = 0; heardFrame = 0
        ambienceNode.stop(); ambienceScheduled = false; engine.stop(); engine.reset()
    }
}
