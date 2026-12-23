// Derived from FoldedGenerator.swift in mattmireles/kokoro-coreml (Apache-2.0).
// Modified for Paper; see UPSTREAM.txt.
import Accelerate
import CoreML
import Foundation

/// The Neural Engine accepts no axis longer than 16,384, so the generator reads
/// time as `rows` rows of `core` frames, each widened by `halo` frames of real
/// neighbouring data on both sides. Masks keep the normalization statistics
/// identical to one uncut signal. The network ends at spectral logits; the
/// inverse transform to audio happens here.
final class FoldedGenerator {
    static let innerRate = 10
    static let outerRate = HarmonicSource.framesPerPitch
    /// One reflected frame and four zeros make the outer width a multiple of 5.
    static let outerExtra = 5

    private let model: MLModel
    private let rows: Int, core: Int, halo: Int
    private var width: Int { core + 2 * halo }
    // The model reads the same buffers for every sentence of this length.
    private let pre: MLMultiArray, harmonics: MLMultiArray, style: MLMultiArray
    private let innerOwned: MLMultiArray, innerValid: MLMultiArray, outerOwned: MLMultiArray, outerValid: MLMultiArray
    private let input: MLFeatureProvider

    init(model: MLModel) throws {
        self.model = model
        guard let shape = model.modelDescription.inputDescriptionsByName["x_pre"]?.multiArrayConstraint?.shape.map(\.intValue), shape.count == 4,
              let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String],
              let halo = metadata["kokoro.fold.halo"].flatMap(Int.init), shape[3] > 2 * halo else {
            throw KokoroPipelineError.unexpectedModel("generator")
        }
        rows = shape[0]; core = shape[3] - 2 * halo; self.halo = halo
        let inner = shape[3] * Self.innerRate, outer = shape[3] * Self.outerRate + Self.outerExtra
        pre = try MLMultiArray(shape: [shape[0], shape[1], 1, shape[3]] as [NSNumber], dataType: .float16)
        harmonics = try MLMultiArray(shape: [shape[0], HarmonicSource.channels, 1, outer] as [NSNumber], dataType: .float16)
        style = try MLMultiArray(shape: [1, 256], dataType: .float16)
        innerOwned = try MLMultiArray(shape: [shape[0], 1, 1, inner] as [NSNumber], dataType: .float16)
        innerValid = try MLMultiArray(shape: [shape[0], 1, 1, inner] as [NSNumber], dataType: .float16)
        outerOwned = try MLMultiArray(shape: [shape[0], 1, 1, outer] as [NSNumber], dataType: .float16)
        outerValid = try MLMultiArray(shape: [shape[0], 1, 1, outer] as [NSNumber], dataType: .float16)
        input = try MLDictionaryFeatureProvider(dictionary: [
            "x_pre": pre, "har": harmonics, "ref_s": style, "sm1": innerOwned, "zm1": innerValid, "sm2": outerOwned, "zm2": outerValid
        ])
    }

    /// - Parameters:
    ///   - decoded: decoder-pre output, (1, 512, T) with T >= `frames`.
    ///   - harmonicValues: `HarmonicSource.features` for the same `frames`.
    ///   - frames: audible 80 Hz frames.
    /// - Returns: `frames * 300` samples at 24 kHz.
    func audio(decoded: MLMultiArray, harmonicValues: [Float], frames: Int, style vector: [Float]) throws -> [Float] {
        guard frames <= rows * core else { throw KokoroPipelineError.unexpectedModel("generator length") }
        let outerFrames = frames * Self.outerRate + 1
        let channelStep = decoded.steps[1]
        decoded.withUnsafeBufferPointer(ofType: Float.self) { source in
            pre.fold(start: start(rate: 1), available: frames) { channel, offset, count, target in
                convert(source.baseAddress! + channel * channelStep + offset, count: count, to: target)
            }
        }
        harmonicValues.withUnsafeBufferPointer { source in
            harmonics.fold(start: start(rate: Self.outerRate), available: outerFrames) { channel, offset, count, target in
                convert(source.baseAddress! + channel * outerFrames + offset, count: count, to: target)
            }
        }
        style.fill(vector)
        mask(owned: innerOwned, valid: innerValid, rate: Self.innerRate, available: frames * Self.innerRate)
        mask(owned: outerOwned, valid: outerValid, rate: Self.outerRate, available: outerFrames)
        guard let logits = try model.prediction(from: input).featureValue(for: "logits")?.multiArrayValue else {
            throw KokoroPipelineError.unexpectedModel("generator output")
        }
        return waveform(logits, frames: outerFrames)
    }

    private func start(rate: Int) -> (Int) -> Int { { row in (row * self.core - self.halo) * rate } }

    /// `valid` marks real frames; `owned` marks each of them in one row only.
    private func mask(owned: MLMultiArray, valid: MLMultiArray, rate: Int, available: Int) {
        let begin = start(rate: rate), span = core * rate
        for row in 0..<rows {
            let first = begin(row), last = row == rows - 1 ? available : min(available, (row + 1) * span)
            valid.fillRow(row, ones: max(0, -first)..<max(0, -first, available - first))
            owned.fillRow(row, ones: (row * span - first)..<max(row * span - first, last - first))
        }
    }

    /// How often a middle frequency bin counts in the inverse transform. It
    /// stands for two bins, so exactly 2. The speech model used up to Paper
    /// 0.7.0 counted it once, which softens everything above about 600 Hz. The
    /// voices keep that familiar balance; 2 gives Kokoro's original sound.
    static let middleBins = 1.0
    /// One-sided inverse transform, window and overlap-add scale in one matrix:
    /// a frame is `inverse` (20 x 22) times its real and imaginary parts.
    private static let inverse: [Float] = {
        let size = HarmonicSource.window, hop = HarmonicSource.hop, bins = HarmonicSource.bins
        let window = (0..<size).map { 0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(size)) }
        let overlap = window.reduce(0) { $0 + $1 * $1 } / Double(hop)
        var matrix = [Float](repeating: 0, count: size * 2 * bins)
        for n in 0..<size {
            for k in 0..<bins {
                let scale = (k == 0 || k == bins - 1 ? 1 : middleBins) / Double(size) * window[n] / overlap
                let angle = 2 * Double.pi * Double(k * n) / Double(size)
                matrix[n * 2 * bins + k] = Float(cos(angle) * scale)
                matrix[n * 2 * bins + bins + k] = Float(-sin(angle) * scale)
            }
        }
        return matrix
    }()

    private func waveform(_ logits: MLMultiArray, frames: Int) -> [Float] {
        let size = HarmonicSource.window, hop = HarmonicSource.hop, bins = HarmonicSource.bins
        let span = core * Self.outerRate, begin = start(rate: Self.outerRate)
        var signal = [Float](repeating: 0, count: (frames - 1) * hop + size)
        let block = 512, values = 2 * bins * block, half = bins * block, steps = logits.steps
        signal.withUnsafeMutableBufferPointer { signal in
            logits.withUnsafeBufferPointer(ofType: Float16.self) { logits in
            withUnsafeTemporaryAllocation(of: Float.self, capacity: 3 * values + size * block) { scratch in
                let spectrum = scratch.baseAddress!, trigonometry = spectrum + values, parts = trigonometry + values, samples = parts + values
                for first in stride(from: 0, to: frames, by: block) {
                    let n = min(block, frames - first)
                    for channel in 0..<(2 * bins) {
                        var frame = first
                        while frame < first + n {
                            // Read each frame from the row that owns it.
                            let row = min(frame / span, rows - 1)
                            let end = row == rows - 1 ? first + n : min(first + n, (row + 1) * span)
                            convert(logits.baseAddress! + row * steps[0] + channel * steps[1] + frame - begin(row), count: end - frame, to: spectrum + channel * n + frame - first)
                            frame = end
                        }
                    }
                    // Logits are log-magnitude and arcsine-like phase.
                    var count = Int32(bins * n)
                    let length = vDSP_Length(bins * n)
                    vvexpf(spectrum, spectrum, &count)
                    vvsinf(spectrum + bins * n, spectrum + bins * n, &count)
                    vvsincosf(trigonometry, trigonometry + half, spectrum + bins * n, &count)
                    vDSP_vmul(spectrum, 1, trigonometry + half, 1, parts, 1, length)
                    vDSP_vmul(spectrum, 1, trigonometry, 1, parts + bins * n, 1, length)
                    vDSP_mmul(Self.inverse, 1, parts, 1, samples, 1, vDSP_Length(size), vDSP_Length(n), vDSP_Length(2 * bins))
                    for index in 0..<size {
                        let target = signal.baseAddress! + first * hop + index
                        vDSP_vadd(target, hop, samples + index * n, 1, target, hop, vDSP_Length(n))
                    }
                }
            }
            }
        }
        return Array(signal[(size / 2)..<(signal.count - size / 2)])
    }
}
