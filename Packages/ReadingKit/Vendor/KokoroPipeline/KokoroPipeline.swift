// Derived from KokoroPipeline.swift, KokoroSynthesisExecutor.swift,
// SplitDuration.swift, BucketSelector.swift and MLMultiArrayHelpers.swift in
// mattmireles/kokoro-coreml (Apache-2.0). Modified for Paper; see UPSTREAM.txt.
import Accelerate
import CoreML
import Foundation
import os

public enum KokoroPipelineError: Error, LocalizedError {
    case unexpectedModel(String)
    public var errorDescription: String? {
        switch self { case .unexpectedModel(let part): "The speech model has an unexpected \(part)." }
    }
}

/// Kokoro-82M split into fixed-length Core ML stages. Attention and convolution
/// run on the Neural Engine; the recurrent layers and the harmonic source, which
/// it cannot run, stay on the CPU. Nothing uses the GPU, so speech also works
/// with the screen off. Calls must not overlap.
public final class KokoroPipeline {
    /// Longest token sequence of one request, both boundary tokens included.
    public static let maxTokens = 128
    /// Samples per duration frame: 25 ms at 24 kHz.
    public static let samplesPerFrame = 600
    /// Duration frames of the bundled 3, 7 and 10 second variants.
    static let lengths = [(seconds: 3, frames: 120), (seconds: 7, frames: 280), (seconds: 10, frames: 400)]

    public enum Prediction {
        case speech(samples: [Float], tokenFrames: [Int])
        /// Longer than the largest variant. Split the text and ask again.
        case tooLong
    }

    /// The last four hold one function per length over the same weights.
    public static let modelNames = ["kokoro_duration_front", "kokoro_duration_back", "kokoro_pitch_front", "kokoro_pitch_back", "kokoro_decoder", "kokoro_generator"]

    private static let log = Logger(subsystem: "app.paper.reader", category: "KokoroPipeline")
    private let directory: URL
    private let units: MLComputeUnits
    private let durations: DurationStage
    private let harmonics = HarmonicSource(longestPitchCount: 2 * lengths.last!.frames)
    private var variants: [Int: Variant] = [:]

    /// Opens the duration model. Each length is opened when first needed.
    public init(directory: URL, computeUnits: MLComputeUnits) throws {
        self.directory = directory; units = computeUnits
        durations = try DurationStage(front: Self.load("kokoro_duration_front", in: directory, units: computeUnits),
                                      back: Self.load("kokoro_duration_back", in: directory, units: .cpuOnly))
    }

    /// - Parameters:
    ///   - tokens: phoneme tokens with a boundary token at each end.
    ///   - style: 256 values of the voice.
    public func predict(tokens: [Int], style: [Float], speed: Float) throws -> Prediction {
        guard (3...Self.maxTokens).contains(tokens.count), style.count == 256 else { throw KokoroPipelineError.unexpectedModel("request length") }
        let timing = try durations.predict(tokens: tokens, style: style, speed: speed)
        let frames = timing.frames.reduce(0, +)
        guard let length = Self.lengths.first(where: { frames <= $0.frames }) else { return .tooLong }
        let samples = try variant(length).predict(timing: timing, frames: frames, style: style, harmonics: harmonics)
        return .speech(samples: samples, tokenFrames: timing.frames)
    }

    /// Opens the models of one length ahead of its first use.
    public static var lengthCount: Int { lengths.count }
    public func open(length index: Int) throws { _ = try variant(Self.lengths[index]) }

    private func variant(_ length: (seconds: Int, frames: Int)) throws -> Variant {
        if let loaded = variants[length.frames] { return loaded }
        func open(_ name: String, _ units: MLComputeUnits) throws -> MLModel {
            try Self.load(name, function: "bucket_\(length.seconds)s", in: directory, units: units)
        }
        let loaded = try Variant(frames: length.frames, pitchFront: open("kokoro_pitch_front", .cpuOnly), pitchBack: open("kokoro_pitch_back", units),
                                 decoder: open("kokoro_decoder", units), generator: FoldedGenerator(model: open("kokoro_generator", units)))
        variants[length.frames] = loaded
        return loaded
    }

    private static func load(_ name: String, function: String? = nil, in directory: URL, units: MLComputeUnits) throws -> MLModel {
        let url = directory.appendingPathComponent("\(name).mlmodelc")
        let configuration = MLModelConfiguration()
        configuration.functionName = function
        configuration.computeUnits = units
        do { return try MLModel(contentsOf: url, configuration: configuration) } catch {
            guard units != .cpuOnly else { throw error }
            log.warning("\(name) did not load for the Neural Engine; using the CPU: \(error.localizedDescription)")
            configuration.computeUnits = .cpuOnly
            return try MLModel(contentsOf: url, configuration: configuration)
        }
    }
}

/// Text features for each token, with the number of frames it is spoken for.
struct SpokenTokens {
    let frames: [Int]
    /// (1, tokens, 640)
    let prosody: MLMultiArray
    /// (1, 512, tokens)
    let text: MLMultiArray
}

private final class DurationStage {
    private let front: MLModel, back: MLModel
    private let ids: MLMultiArray, mask: MLMultiArray, voice: MLMultiArray, pace: MLMultiArray

    init(front: MLModel, back: MLModel) throws {
        self.front = front; self.back = back
        ids = try MLMultiArray(shape: [1, KokoroPipeline.maxTokens as NSNumber], dataType: .int32)
        mask = try MLMultiArray(shape: [1, KokoroPipeline.maxTokens as NSNumber], dataType: .int32)
        voice = try MLMultiArray(shape: [1, 256], dataType: .float16)
        pace = try MLMultiArray(shape: [1], dataType: .float16)
    }

    func predict(tokens: [Int], style: [Float], speed: Float) throws -> SpokenTokens {
        ids.withUnsafeMutableBufferPointer(ofType: Int32.self) { values, _ in
            for index in values.indices { values[index] = index < tokens.count ? Int32(tokens[index]) : 0 }
        }
        mask.withUnsafeMutableBufferPointer(ofType: Int32.self) { values, _ in
            for index in values.indices { values[index] = index < tokens.count ? 1 : 0 }
        }
        voice.fill(style)
        pace.fill([speed])
        let encoded = try front.outputs(["input_ids": ids, "attention_mask": mask])
        let result = try back.outputs([
            "d_en": encoded.array("d_en"), "t_cnn": encoded.array("t_cnn"), "ref_s": voice, "speed": pace, "attention_mask": mask
        ])
        let durations = try result.array("pred_dur"), step = durations.strides.last!.intValue
        let frames = durations.withUnsafeBufferPointer(ofType: Int32.self) { values in tokens.indices.map { max(1, Int(values[$0 * step])) } }
        return try SpokenTokens(frames: frames, prosody: result.array("d"), text: result.array("t_en"))
    }
}

/// The stages whose length is fixed: pitch and energy, acoustic decoder, generator.
private final class Variant {
    private let frames: Int
    private let pitchFront: MLModel, pitchBack: MLModel, decoder: MLModel
    private let generator: FoldedGenerator
    private let prosody: MLMultiArray, prosodyMask: MLMultiArray, prosodyStyle: MLMultiArray
    private let text: MLMultiArray, textMask: MLMultiArray, voice: MLMultiArray, pitch: MLMultiArray, energy: MLMultiArray

    init(frames: Int, pitchFront: MLModel, pitchBack: MLModel, decoder: MLModel, generator: FoldedGenerator) throws {
        self.frames = frames; self.pitchFront = pitchFront; self.pitchBack = pitchBack; self.decoder = decoder; self.generator = generator
        let time = frames as NSNumber, double = 2 * frames as NSNumber
        prosody = try MLMultiArray(shape: [1, 640, time], dataType: .float16)
        prosodyMask = try MLMultiArray(shape: [1, 1, time], dataType: .float16)
        prosodyStyle = try MLMultiArray(shape: [1, 128], dataType: .float16)
        text = try MLMultiArray(shape: [1, 512, time], dataType: .float32)
        textMask = try MLMultiArray(shape: [1, 1, time], dataType: .float32)
        voice = try MLMultiArray(shape: [1, 256], dataType: .float32)
        pitch = try MLMultiArray(shape: [1, 1, double], dataType: .float32)
        energy = try MLMultiArray(shape: [1, 1, double], dataType: .float32)
    }

    func predict(timing: SpokenTokens, frames spoken: Int, style: [Float], harmonics: HarmonicSource) throws -> [Float] {
        prosody.spread(timing.prosody, tokenAxis: 1, channelAxis: 2, frames: timing.frames, as: Float16.self)
        prosodyMask.fillRow(0, ones: 0..<spoken)
        prosodyStyle.fill(Array(style[128...]))
        let shared = try pitchFront.outputs(["en": prosody, "mask": prosodyMask]).array("x")
        let curves = try pitchBack.outputs(["x": shared, "s": prosodyStyle, "mask": prosodyMask])
        let pitchValues = try curves.array("F0_pred").values(), energyValues = try curves.array("N_pred").values()

        text.spread(timing.text, tokenAxis: 2, channelAxis: 1, frames: timing.frames, as: Float.self)
        textMask.withUnsafeMutableBufferPointer(ofType: Float.self) { values, _ in
            for index in values.indices { values[index] = index < spoken ? 1 : 0 }
        }
        voice.fill(style); pitch.fill(pitchValues); energy.fill(energyValues)
        let decoded = try decoder.outputs(["asr": text, "f0": pitch, "n_input": energy, "ref_s": voice, "mask": textMask]).array("x_pre")
        let source = harmonics.features(pitch: Array(pitchValues.prefix(2 * spoken)))
        return try generator.audio(decoded: decoded, harmonicValues: source.values, frames: 2 * spoken, style: style)
    }
}

// MARK: - Tensors

extension MLModel {
    fileprivate func outputs(_ inputs: [String: MLMultiArray]) throws -> MLFeatureProvider {
        try prediction(from: MLDictionaryFeatureProvider(dictionary: inputs))
    }
}

extension MLFeatureProvider {
    fileprivate func array(_ name: String) throws -> MLMultiArray {
        guard let value = featureValue(for: name)?.multiArrayValue else { throw KokoroPipelineError.unexpectedModel("output (\(name))") }
        return value
    }
}

func convert(_ source: UnsafePointer<Float>, count: Int, to target: UnsafeMutablePointer<Float16>) {
    var input = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: source), height: 1, width: vImagePixelCount(count), rowBytes: count * 4)
    var output = vImage_Buffer(data: target, height: 1, width: vImagePixelCount(count), rowBytes: count * 2)
    vImageConvert_PlanarFtoPlanar16F(&input, &output, vImage_Flags(kvImageDoNotTile))
}

func convert(_ source: UnsafePointer<Float16>, count: Int, to target: UnsafeMutablePointer<Float>) {
    var input = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: source), height: 1, width: vImagePixelCount(count), rowBytes: count * 2)
    var output = vImage_Buffer(data: target, height: 1, width: vImagePixelCount(count), rowBytes: count * 4)
    vImageConvert_Planar16FtoPlanarF(&input, &output, vImage_Flags(kvImageDoNotTile))
}

extension MLMultiArray {
    /// Core ML pads the rows of Neural Engine outputs, so only the last axis is contiguous.
    var steps: [Int] { strides.map(\.intValue) }

    /// Replaces a contiguous buffer, clearing whatever `values` does not cover.
    func fill(_ values: [Float]) {
        let used = min(values.count, count)
        withUnsafeMutableBytes { bytes, _ in
            memset(bytes.baseAddress!, 0, bytes.count)
            values.withUnsafeBufferPointer { source in
                if dataType == .float16 { convert(source.baseAddress!, count: used, to: bytes.baseAddress!.assumingMemoryBound(to: Float16.self)) }
                else { memcpy(bytes.baseAddress!, source.baseAddress!, used * 4) }
            }
        }
    }

    /// Sets one row of a half-precision mask to 1 inside `ones` and 0 outside.
    func fillRow(_ row: Int, ones: Range<Int>) {
        let width = shape.last!.intValue
        withUnsafeMutableBytes { bytes, strides in
            let line = bytes.baseAddress!.assumingMemoryBound(to: Float16.self) + row * strides[0]
            for index in 0..<width { line[index] = ones.contains(index) ? 1 : 0 }
        }
    }

    /// The last axis of a half-precision (1, n) output.
    func values() -> [Float] {
        let count = shape.last!.intValue
        return withUnsafeBufferPointer(ofType: Float16.self) { source in
            [Float](unsafeUninitializedCapacity: count) { target, used in convert(source.baseAddress!, count: count, to: target.baseAddress!); used = count }
        }
    }

    /// Repeats every token's half-precision features for as long as the token is
    /// spoken, into this (1, channels, time) buffer. The rest becomes zero.
    func spread<Value: BinaryFloatingPoint>(_ source: MLMultiArray, tokenAxis: Int, channelAxis: Int, frames: [Int], as type: Value.Type) {
        let channels = shape[1].intValue, time = shape[2].intValue
        let from = source.steps, tokenStep = from[tokenAxis], channelStep = from[channelAxis]
        source.withUnsafeBufferPointer(ofType: Float16.self) { input in
            withUnsafeMutableBytes { bytes, strides in
                let output = bytes.baseAddress!.assumingMemoryBound(to: Value.self)
                for channel in 0..<channels {
                    let line = output + channel * strides[1]
                    var frame = 0
                    for (token, duration) in frames.enumerated() {
                        let value = Value(input[token * tokenStep + channel * channelStep]), end = min(time, frame + duration)
                        while frame < end { line[frame] = value; frame += 1 }
                    }
                    while frame < time { line[frame] = 0; frame += 1 }
                }
            }
        }
    }

    /// Cuts a (channels, `available`) signal into this (rows, channels, 1, width)
    /// half-precision buffer. Row `r` begins at `start(r)`; outside is zero.
    func fold(start: (Int) -> Int, available: Int, copy: (_ channel: Int, _ offset: Int, _ count: Int, _ target: UnsafeMutablePointer<Float16>) -> Void) {
        let rows = shape[0].intValue, channels = shape[1].intValue, width = shape[3].intValue
        withUnsafeMutableBytes { bytes, strides in
            let base = bytes.baseAddress!.assumingMemoryBound(to: Float16.self)
            for row in 0..<rows {
                let begin = start(row), first = min(max(begin, 0), max(available, 0)), last = max(first, min(begin + width, available))
                for channel in 0..<channels {
                    let line = base + row * strides[0] + channel * strides[1]
                    let lead = last > first ? first - begin : width
                    memset(line, 0, lead * 2)
                    guard last > first else { continue }
                    copy(channel, first, last - first, line + lead)
                    memset(line + lead + last - first, 0, (width - lead - last + first) * 2)
                }
            }
        }
    }
}
