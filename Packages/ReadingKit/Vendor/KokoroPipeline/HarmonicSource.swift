// Derived from HarmonicSource.swift in mattmireles/kokoro-coreml (Apache-2.0).
// Modified for Paper; see UPSTREAM.txt.
import Accelerate
import Foundation

/// Kokoro's hn-NSF excitation: nine harmonics of F0 plus noise, merged by the
/// model's learned layer and transformed to log-free magnitude and phase.
/// Core ML cannot keep the phase precise, so this stage runs on the CPU.
struct HarmonicSource {
    /// Audio samples per 80 Hz F0 value.
    static let samplesPerPitch = 300
    static let window = 20
    static let hop = 5
    static let bins = 11
    static let channels = 2 * bins
    /// Transform frames per F0 value; a signal of n values has n * 60 + 1.
    static let framesPerPitch = samplesPerPitch / hop

    /// `SourceModuleHnNSF.l_linear` from runtime/hnsf_weights.json.
    private static let weights: [Float] = [
        -0.08154186606407166, -0.1851966679096222, -0.18263398110866547, -0.17837205529212952, -0.09873894602060318,
        0.0826403945684433, 0.08743999153375626, -0.39068546891212463, -0.5477443337440491
    ]
    private static let bias: Float = -0.02945026010274887
    private static let sineLevel: Float = 0.1
    private static let voicedNoise: Float = 0.003
    private static let voicedPitch: Float = 10

    /// Independent noise in each harmonic, weighted and summed, is one normal
    /// stream whose deviation is scaled by the length of the weight vector.
    private let noise: [Float]

    init(longestPitchCount: Int) {
        let gain = Self.weights.reduce(0) { $0 + $1 * $1 }.squareRoot()
        noise = Self.gaussian(count: (longestPitchCount + 1) * Self.samplesPerPitch, scale: gain)
    }

    /// Magnitude rows followed by phase rows, `channels` x (`pitch.count` * 60 + 1).
    func features(pitch: [Float]) -> (values: [Float], frames: Int) {
        // One silent value after the end fills the last transform windows.
        let signal = waveform(pitch: pitch + [0])
        let frames = pitch.count * Self.framesPerPitch + 1
        return (Self.transform(signal, frames: frames), frames)
    }

    private func waveform(pitch: [Float]) -> [Float] {
        let step = Self.samplesPerPitch, count = pitch.count * step
        let length = vDSP_Length(count), stride = (count + 7) & ~7
        return [Float](unsafeUninitializedCapacity: stride) { result, used in
            withUnsafeTemporaryAllocation(of: Float.self, capacity: 3 * stride) { scratch in
                let phase = scratch.baseAddress!, sine = phase + stride, cosine = sine + stride
                let merged = result.baseAddress!
                // Phase in half turns, linear between the centres of two pitch
                // values. Accumulate in Double: Float drifts within seconds.
                var cycles = Double(pitch[0]) / 80
                var held = Float(2 * (cycles - cycles.rounded(.down)))
                vDSP_vfill(&held, phase, 1, vDSP_Length(step / 2))
                for index in 0..<(pitch.count - 1) {
                    let slope = Double(pitch[index + 1]) / 24_000
                    cycles -= cycles.rounded(.down)
                    var start = Float(2 * (cycles + slope / 2)), increment = Float(2 * slope)
                    vDSP_vramp(&start, &increment, phase + index * step + step / 2, 1, vDSP_Length(step))
                    cycles += slope * Double(step)
                }
                held = Float(2 * (cycles - cycles.rounded(.down)))
                vDSP_vfill(&held, phase + count - step / 2, 1, vDSP_Length(stride - count + step / 2))
                var padded = Int32(stride)
                vvsinpif(sine, phase, &padded)
                vvcospif(cosine, phase, &padded)
                // Harmonic k is sin(k * x). Clenshaw's recurrence sums all nine
                // from one sine/cosine pair instead of nine sine evaluations.
                for index in Swift.stride(from: 0, to: stride, by: 8) {
                    let s = UnsafeRawPointer(sine + index).loadUnaligned(as: SIMD8<Float>.self)
                    let c = UnsafeRawPointer(cosine + index).loadUnaligned(as: SIMD8<Float>.self)
                    let twice = c + c
                    var next = SIMD8<Float>(repeating: 0), after = next
                    for weight in Self.weights.reversed() {
                        let value = weight + twice * next - after
                        after = next; next = value
                    }
                    UnsafeMutableRawPointer(merged + index).storeBytes(of: next * s, as: SIMD8<Float>.self)
                }
                noise.withUnsafeBufferPointer { noise in
                    for (index, value) in pitch.enumerated() {
                        let voiced = value > Self.voicedPitch, first = index * step
                        var level = voiced ? Self.sineLevel : 0, spread = voiced ? Self.voicedNoise : Self.sineLevel / 3
                        vDSP_vsmsma(merged + first, 1, &level, noise.baseAddress! + first, 1, &spread, merged + first, 1, vDSP_Length(step))
                    }
                }
                var offset = Self.bias, total = Int32(count)
                vDSP_vsadd(merged, 1, &offset, merged, 1, length)
                vvtanhf(merged, merged, &total)
            }
            used = count
        }
    }

    private static let basis: (real: [Float], imaginary: [Float]) = {
        var real = [Float](repeating: 0, count: bins * window), imaginary = real
        for k in 0..<bins {
            for n in 0..<window {
                let hann = 0.5 * (1 - cos(2 * Float.pi * Float(n) / Float(window)))
                let angle = 2 * Float.pi * Float(k * n) / Float(window)
                real[k * window + n] = hann * cos(angle)
                imaginary[k * window + n] = -hann * sin(angle)
            }
        }
        return (real, imaginary)
    }()

    /// Centred short-time transform with replicated edges, as in `TorchSTFT`.
    private static func transform(_ signal: [Float], frames: Int) -> [Float] {
        let edge = window / 2
        var padded = [Float](repeating: signal[0], count: edge)
        padded.reserveCapacity(signal.count + 2 * edge)
        padded += signal
        padded += [Float](repeating: signal[signal.count - 1], count: edge)
        var output = [Float](repeating: 0, count: channels * frames)
        // Short blocks keep the signal and its spectrum in the first-level cache.
        let block = 512
        padded.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { out in
                withUnsafeTemporaryAllocation(of: Float.self, capacity: 3 * block) { scratch in
                    let real = scratch.baseAddress!, imaginary = real + block, power = imaginary + block
                    for first in stride(from: 0, to: frames, by: block) {
                        var count = Int32(min(block, frames - first)), floor: Float = 1e-14
                        let length = vDSP_Length(count), source = input.baseAddress! + first * hop
                        for k in 0..<bins {
                            basis.real.withUnsafeBufferPointer { vDSP_desamp(source, hop, $0.baseAddress! + k * window, real, length, vDSP_Length(window)) }
                            if k == 0 || k == bins - 1 {
                                // Exactly real. Keep +0 so that a negative value
                                // has phase +pi, as in the reference.
                                vDSP_vclr(imaginary, 1, length)
                            } else {
                                basis.imaginary.withUnsafeBufferPointer { vDSP_desamp(source, hop, $0.baseAddress! + k * window, imaginary, length, vDSP_Length(window)) }
                            }
                            vDSP_vsq(real, 1, power, 1, length)
                            vDSP_vma(imaginary, 1, imaginary, 1, power, 1, power, 1, length)
                            vDSP_vsadd(power, 1, &floor, power, 1, length)
                            vvsqrtf(out.baseAddress! + k * frames + first, power, &count)
                            vvatan2f(out.baseAddress! + (bins + k) * frames + first, imaginary, real, &count)
                        }
                    }
                }
            }
        }
        return output
    }

    /// Box-Muller transform over a fixed SplitMix/xorshift stream, so the same
    /// text always sounds the same.
    private static func gaussian(count: Int, scale: Float) -> [Float] {
        var state: UInt64 = 42 &+ 0x9E37_79B9_7F4A_7C15
        state = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        state = (state ^ (state >> 27)) &* 0x94D0_49BB_1331_11EB
        state ^= state >> 31
        func next() -> Float {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Float(state & 0xFF_FFFF) / Float(0xFF_FFFF)
        }
        let pairs = (count + 1) / 2
        var radius = [Float](repeating: 0, count: pairs), angle = radius, sine = radius, cosine = radius
        for index in 0..<pairs { radius[index] = max(.ulpOfOne, next()); angle[index] = 2 * next() }
        var length = Int32(pairs)
        vvlogf(&radius, radius, &length)
        for index in 0..<pairs { radius[index] = (-2 * radius[index]).squareRoot() * scale }
        vvsinpif(&sine, angle, &length); vvcospif(&cosine, angle, &length)
        var values = [Float](repeating: 0, count: 2 * pairs)
        for index in 0..<pairs { values[2 * index] = radius[index] * cosine[index]; values[2 * index + 1] = radius[index] * sine[index] }
        return Array(values.prefix(count))
    }
}
