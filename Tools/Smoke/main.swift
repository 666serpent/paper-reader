import Foundation
import AVFoundation
import KokoroCoreML
import CoreML
import ReaderCore

final class StartupResults: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = 0
    private var failures: [String] = []
    func record(_ failure: String?) {
        lock.lock(); defer { lock.unlock() }
        completed += 1
        if let failure { failures.append(failure) }
    }
    func verify() {
        lock.lock(); defer { lock.unlock() }
        precondition(completed == 3 && failures.isEmpty, "Concurrent startup failed: \(failures)")
    }
}

let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
let models = root.appendingPathComponent("App/Resources/Models")
if CommandLine.arguments.contains("--compare-compute") {
    try compareComputePolicies(models: models)
    exit(EXIT_SUCCESS)
}
let engine = try KokoroEngine(modelDirectory: models, computeUnits: CommandLine.arguments.contains("--neural") ? .cpuAndNeuralEngine : .cpuOnly)
// Reproduce a preview arriving immediately while the model is loading.
// Real Core ML predictions must stay serialized through all warmup work.
let startupResults = StartupResults()
let group = DispatchGroup()
for voice in ["af_bella", "af_heart", "am_michael"] {
    group.enter()
    let request = Thread {
        defer { group.leave() }
        do {
            let output = try engine.synthesize(text: "Some books ask to be read. Others ask to be heard. Find a voice that feels like home.", voice: voice)
            let valid = engine.isReady && !output.samples.isEmpty && output.samples.allSatisfy(\.isFinite)
                && output.samples.contains { abs($0) > 0.001 }
            startupResults.record(valid ? nil : "\(voice): model not ready or invalid audio")
        } catch { startupResults.record("\(voice): \(error.localizedDescription)") }
    }
    // Match the small caller stack recorded in the iPhone preview crash.
    request.stackSize = 512 * 1024
    request.start()
}
precondition(group.wait(timeout: .now() + 120) == .success, "Model startup timed out")
startupResults.verify()
print("PASS concurrent cold startup: three previews from 512 KB threads produced finite speech after warmup")
do {
    _ = try engine.synthesize(text: "An unavailable voice should report an error.", voice: "missing_voice")
    fatalError("An unavailable voice unexpectedly succeeded")
} catch { print("PASS synthesis worker propagates voice errors without stopping") }
let text = "Some books ask to be read. Others ask to be heard. Welcome to Still."
let start = Date()
let result = try engine.synthesize(text: text, voice: "af_bella")
guard !result.samples.isEmpty, result.samples.allSatisfy(\.isFinite), result.samples.contains(where: { abs($0) > 0.001 }) else { fatalError("No valid speech") }
let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(result.samples.count))!
buffer.frameLength = buffer.frameCapacity
result.samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
func writeSample(_ buffer: AVAudioPCMBuffer, to url: URL) throws {
    // Close before process exit so the WAV frame count/header is finalized.
    let file = try AVAudioFile(forWriting: url, settings: buffer.format.settings)
    try file.write(from: buffer)
}
try writeSample(buffer, to: root.appendingPathComponent("Bella-sample.wav"))
print("PASS Bella: \(result.samples.count) finite PCM samples; \(Double(result.samples.count)/24000) sec audio; \(Date().timeIntervalSince(start)) sec generation including warmup")
let alignedText = "Again, again. 📖 A café feels like home."
let aligned = try engine.synthesize(text: alignedText, voice: "af_bella")
let spokenWords = aligned.wordTimings.map { (alignedText as NSString).substring(with: $0.range) }
precondition(spokenWords == ["Again", "again", "A", "café", "feels", "like", "home"], "Source word alignment failed: \(spokenWords)")
precondition(aligned.wordTimings.allSatisfy { $0.start >= 0 && $0.end > $0.start && $0.end <= aligned.duration })
precondition(zip(aligned.wordTimings, aligned.wordTimings.dropFirst()).allSatisfy { $0.start <= $1.start && $0.end <= $1.start + 0.001 })
let restored = try JSONDecoder().decode([WordTiming].self, from: JSONEncoder().encode(aligned.wordTimings))
precondition(restored == aligned.wordTimings)
print("PASS real word timestamps: repeated words, Unicode offsets, ordered audible intervals and cached metadata")
for voice in ["af_bella", "af_nicole"] {
    let empty = try engine.synthesize(ipa: "\\📖\u{200B}", voice: voice)
    precondition(empty.tokenCount == 0 && empty.samples.isEmpty)
    let artifact = try engine.synthesize(text: "\\", voice: voice)
    precondition(artifact.samples.allSatisfy(\.isFinite))
    let short = try engine.synthesize(text: "A.", voice: voice)
    precondition(!short.samples.isEmpty && short.samples.allSatisfy(\.isFinite))
}
print("PASS unsupported-symbol inputs and short real speech: Bella/Nicole continue without invalid two-token predictions")
for voice in ["af_heart", "am_michael"] {
 let r = try engine.synthesize(text: "Your books stay with you, even in airplane mode.", voice: voice)
 guard !r.samples.isEmpty, r.samples.allSatisfy(\.isFinite) else { fatalError("Invalid \(voice)") }
 print("PASS \(voice): \(r.samples.count) finite samples")
}
