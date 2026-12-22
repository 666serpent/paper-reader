#if DEBUG
import Foundation
import ReaderCore
import CoreML
import Darwin
#if os(iOS)
import UIKit
#endif

/// Exercises real iPhone audio, highlighting and scrolling without touching the
/// user's library. Run the PlaybackSmoke scheme with the phone as destination.
@MainActor enum PlaybackSmoke {
    nonisolated static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("--playback-smoke") || ProcessInfo.processInfo.arguments.contains("--memory-profile") || ProcessInfo.processInfo.arguments.contains("--compute-plan") }
    private static var started = false
    nonisolated static func memoryMiB() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint / 1_048_576 : 0
    }
    static func run(store: ReaderStore, player: SpeechPlayer) async {
        guard enabled, !started else { return }
        setbuf(stdout, nil)
        started = true
        if ProcessInfo.processInfo.arguments.contains("--compute-plan") {
            await inspectComputePlan(directory: player.worker.directory)
            return
        }
        let sampler = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "Paper.MemoryProbe"))
        sampler.schedule(deadline: .now(), repeating: .milliseconds(500))
        sampler.setEventHandler { print("PAPER_MEMORY_MIB: \(memoryMiB())") }
        sampler.resume()
        defer { sampler.cancel() }
        if ProcessInfo.processInfo.arguments.contains("--memory-profile") {
            await profile(store: store, player: player)
            return
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let source = support.appendingPathComponent("StillReader/Library")
        let saved = (try? Data(contentsOf: source.appendingPathComponent("library.json")))
            .flatMap { try? JSONDecoder().decode([Book].self, from: $0) } ?? []
        let book = saved.max { ($0.lastOpened ?? $0.importedAt) < ($1.lastOpened ?? $1.importedAt) } ?? ReaderStore.welcome
        let assets = source.appendingPathComponent(book.id.uuidString)
        let target = store.repository.directory.appendingPathComponent(book.id.uuidString)
        if FileManager.default.fileExists(atPath: assets.path), !FileManager.default.fileExists(atPath: target.path) {
            try? FileManager.default.copyItem(at: assets, to: target)
        }
        print("PAPER_SMOKE: saved=\(!saved.isEmpty), voice=\(book.voiceID), speed=\(book.speed), chapter=\(book.position.chapter), segment=\(book.position.segment), finished=\(book.finished)")
        store.books = [book]
        store.open(book.id)
        print("PAPER_SMOKE: opening isolated book copy")
        do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
        player.load(book.id)
        print("PAPER_SMOKE: pressing Play")
        player.play()
        var audibleSeconds = 0
        for second in 1...90 {
            do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            print("PAPER_SMOKE: t=\(second), playing=\(player.playing), preparing=\(player.generating), segment=\(player.position.segment)")
            if let error = player.error { print("PAPER_SMOKE_FAIL: \(error)"); return }
            if player.playing && !player.generating { audibleSeconds += 1 }
            if player.book?.finished == true { print("PAPER_SMOKE: replaying a finished book"); player.play() }
            if audibleSeconds >= 15 {
                player.pause()
                print("PAPER_SMOKE_PASS: 15 seconds of playback with the real reader visible")
                return
            }
        }
        player.pause()
        print("PAPER_SMOKE_FAIL: playback did not reach 15 seconds before timeout")
    }

    /// Deterministic, cache-cold workload. Uses generated text in the isolated
    /// debug library, leaving personal books/positions untouched.
    private static func profile(store: ReaderStore, player: SpeechPlayer) async {
        let texts = [
            "The window was open, and the sound of the rain filled the quiet room.",
            "She set the book beside the lamp and watched the light move across the page, waiting for the next part of the story to begin.",
            "Beyond the garden, the narrow path continued through the trees toward the coast."
        ]
        let book = Book(title: "Performance check", author: "Paper", chapters: [Chapter(title: "Reading", blocks: (0..<45).map { ReadingBlock(text: texts[$0 % texts.count] + " This is passage \($0 + 1).") })])
        let originalRate = store.readingRefreshRate, originalKeepAwake = store.keepAwake
        defer { store.readingRefreshRate = originalRate; store.keepAwake = originalKeepAwake }
        // Use the reader's normal idle policy. Diagnostic preferences are
        // process-local so a terminated run cannot overwrite the user's settings.
        store.keepAwake = true
        store.readingRefreshRate = .standard
        store.books = [book]; store.open(book.id); player.load(book.id)
        try? await Task.sleep(for: .seconds(1))
        #if os(iOS)
        var observedAwake = false
        #endif
        print("PAPER_PROFILE: compute=\(ProcessInfo.processInfo.arguments.contains("--speech-cpu-only") ? "cpu" : "cpu+neural"), phase=cold")
        player.play()
        var standardSeconds = 0, proMotionSeconds = 0
        for second in 1...90 {
            do { try await Task.sleep(for: .seconds(1)) } catch { player.stop(); return }
            if second == 10, !player.playing {
                print("PAPER_PROFILE: retrying Play after initial audio interruption")
                player.play()
            }
            if player.playing && !player.generating {
                #if os(iOS)
                if UIApplication.shared.isIdleTimerDisabled { observedAwake = true }
                #endif
                if second < 30 { standardSeconds += 1 }
                else if second < 65 { proMotionSeconds += 1 }
            }
            if second == 30 { store.readingRefreshRate = .proMotion; print("PAPER_PROFILE: phase=120Hz") }
            if second == 45 {
                player.setSpeed(3)
                player.scheduleSleep(after: 20)
                print("PAPER_PROFILE: phase=3x sleepTimer=20s")
            }
            if second == 68 {
                guard player.sleepUntil == nil, !player.playing, player.bufferedSeconds == 0 else {
                    print("PAPER_PROFILE_FAIL: sleep timer did not stop playback"); player.stop(); return
                }
                #if os(iOS)
                guard observedAwake, !UIApplication.shared.isIdleTimerDisabled else {
                    print("PAPER_PROFILE_FAIL: focused playback and Auto-Lock transition not observed"); return
                }
                print("PAPER_PROFILE: focus held the screen awake and expiry restored the idle timer")
                #endif
            }
            if let error = player.error { print("PAPER_PROFILE_FAIL: \(error)"); player.stop(); return }
            if second % 5 == 0 { print("PAPER_PROFILE: t=\(second), playing=\(player.playing), preparing=\(player.generating), segment=\(player.position.segment)") }
        }
        guard standardSeconds >= 10, proMotionSeconds >= 10, player.position.segment > 0 else {
            print("PAPER_PROFILE_FAIL: playback interrupted; 60Hz=\(standardSeconds)s, 120Hz=\(proMotionSeconds)s, segment=\(player.position.segment)")
            return
        }
        print("PAPER_PROFILE_PASS: completed cold generation, 60Hz=\(standardSeconds)s, 120Hz=\(proMotionSeconds)s, speed change and sleep timer")
    }

    /// Anticipated device assignments, not a claim that every prediction uses
    /// the Neural Engine. A low-overhead alternative to a large Core ML trace.
    private static func inspectComputePlan(directory: URL) async {
        for name in ["kokoro_frontend", "kokoro_backend"] {
            do {
                let configuration = MLModelConfiguration(); configuration.computeUnits = .cpuAndNeuralEngine
                let plan = try await MLComputePlan.load(contentsOf: directory.appendingPathComponent(name + ".mlmodelc"), configuration: configuration)
                var preferred: [String: Int] = [:], neuralSupported = 0
                func count(_ usage: MLComputePlan.DeviceUsage?) {
                    guard let usage else { preferred["unknown", default: 0] += 1; return }
                    let label: String
                    switch usage.preferred { case .cpu: label = "cpu"; case .neuralEngine: label = "neural"; case .gpu: label = "gpu"; @unknown default: label = "unknown" }
                    preferred[label, default: 0] += 1
                    if usage.supported.contains(where: { if case .neuralEngine = $0 { return true }; return false }) { neuralSupported += 1 }
                }
                func visit(_ structure: MLModelStructure) {
                    switch structure {
                    case .neuralNetwork(let network): for layer in network.layers { count(plan.deviceUsage(for: layer)) }
                    case .program(let program):
                        func block(_ value: MLModelStructure.Program.Block) {
                            for operation in value.operations { count(plan.deviceUsage(for: operation)); for nested in operation.blocks { block(nested) } }
                        }
                        for function in program.functions.values { block(function.block) }
                    case .pipeline(let pipeline): for model in pipeline.subModels { visit(model) }
                    case .unsupported: print("PAPER_COMPUTE_PLAN: unsupported structure")
                    @unknown default: break
                    }
                }
                visit(plan.modelStructure)
                print("PAPER_COMPUTE_PLAN: model=\(name), preferred=\(preferred), neuralSupported=\(neuralSupported)")
            } catch { print("PAPER_COMPUTE_PLAN_FAIL: \(name): \(error.localizedDescription)") }
        }
    }
}
#endif
