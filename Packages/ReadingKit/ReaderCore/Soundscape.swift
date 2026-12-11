import Foundation

public enum Soundscape: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, fireplace, rain, storm, winterWind, coast
    public var id: String { rawValue }
    public var title: String {
        switch self { case .off: return "Off"; case .fireplace: return "Fireplace"; case .rain: return "Rain"; case .storm: return "Storm"; case .winterWind: return "Winter wind"; case .coast: return "Coast" }
    }
    public var symbol: String {
        switch self { case .off: return "speaker.slash"; case .fireplace: return "flame"; case .rain: return "cloud.rain"; case .storm: return "cloud.bolt.rain"; case .winterWind: return "wind.snow"; case .coast: return "water.waves" }
    }
}

/// Original, procedural ambience. No recordings, external licenses or downloads.
public enum SoundscapeSynthesizer {
    public static func samples(for scene: Soundscape, seconds: Double = 18, sampleRate: Double = 24_000) -> [Float] {
        guard scene != .off, seconds > 0, seconds <= 60, sampleRate > 0 else { return [] }
        let count = Int(seconds * sampleRate)
        var result = [Float](repeating: 0, count: count)
        var seed: UInt64 = 0xD1B54A32D192ED03
        var low: Float = 0, brown: Float = 0, crackle: Float = 0
        for i in 0..<count {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            let noise = Float(seed & 0xFFFF) / 32768 - 1
            low = low * 0.96 + noise * 0.04
            brown = max(-1, min(1, (brown + noise * 0.025) * 0.997))
            let t = Double(i) / sampleRate
            let slow = Float(0.5 + 0.5 * sin(2 * .pi * t / seconds * 2))
            let value: Float
            switch scene {
            case .off: value = 0
            case .rain: value = noise * 0.1 + low * 0.4
            case .fireplace:
                if seed % 2200 == 0 { crackle = Float((seed >> 16) & 255) / 255 }
                crackle *= 0.985
                value = brown * 0.6 + low * 0.25 + crackle * noise * 0.5
            case .storm:
                let thunder = Float(pow(max(0, sin(2 * .pi * t / seconds)), 4))
                value = noise * 0.07 + low * 0.3 + brown * (0.25 + thunder * 0.6)
            case .winterWind: value = (brown * 0.65 + low * 0.45) * (0.4 + slow * 0.6)
            case .coast:
                let wave = Float(pow(0.5 + 0.5 * sin(2 * .pi * t / seconds * 3), 1.8))
                value = (noise * 0.09 + low * 0.7 + brown * 0.3) * (0.12 + wave * 0.88)
            }
            result[i] = max(-0.6, min(0.6, value))
        }
        // Join the tail into the head, then remove the duplicated head. Looping
        // has a continuous noise/low-frequency state rather than a silent fade.
        let overlap = min(count / 4, Int(sampleRate * 0.2))
        if overlap > 1 {
            for i in 0..<overlap {
                let mix = Float(i) / Float(overlap - 1)
                result[count - overlap + i] = result[count - overlap + i] * (1 - mix) + result[i] * mix
            }
            result.removeFirst(overlap)
        }
        return result
    }
}
