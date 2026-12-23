import CoreML
import Foundation
import KokoroCoreML

/// A small, file-free comparison of the two allowed processor configurations.
/// Run each with a fresh engine, in both orders. Time only warm, uncached
/// synthesis. Neither elapsed time nor permission identifies the actual device.
func compareComputePolicies(models: URL) throws {
    let passages = [
        ("af_bella", "Before the sun rose, the little boat had left the harbor."),
        ("af_nicole", "A thin thread of light appeared beneath the door."),
        ("am_michael", "He put the letter back and went quietly down the stairs.")
    ]
    let order: [MLComputeUnits] = [.cpuOnly, .cpuAndNeuralEngine, .cpuAndNeuralEngine, .cpuOnly]
    for (index, units) in order.enumerated() {
        weak var probe: KokoroEngine?
        var audio = 0.0, elapsed = 0.0
        try autoreleasepool {
            let engine = try KokoroEngine(modelDirectory: models, computeUnits: units)
            probe = engine
            _ = try engine.synthesize(text: "Ready to read.", voice: "af_bella")
            for _ in 0..<2 {
                for (voice, passage) in passages {
                    try autoreleasepool {
                        let start = ProcessInfo.processInfo.systemUptime
                        let result = try engine.synthesize(text: passage, voice: voice)
                        elapsed += ProcessInfo.processInfo.systemUptime - start
                        precondition((3...128).contains(result.tokenCount) && !result.wordTimings.isEmpty)
                        precondition(result.samples.allSatisfy(\.isFinite) && result.samples.contains { abs($0) > 0.001 })
                        audio += result.duration
                    }
                }
            }
        }
        // The worker signals its caller just before draining the job closure.
        for _ in 0..<100 where probe != nil { Thread.sleep(forTimeInterval: 0.01) }
        precondition(probe == nil, "A finished speech engine is still retained")
        let label = units == .cpuOnly ? "cpu" : "cpu+neural"
        print("PASS round=\(index + 1) policy=\(label) renders=\(passages.count * 2) audioSeconds=\(audio) wallSeconds=\(elapsed) released=true")
    }
}
