#if DEBUG
import Foundation
import ReaderCore
import Darwin

/// Exercises real iPhone audio, highlighting and scrolling without touching the
/// user's library. Run the PlaybackSmoke scheme with the phone as destination.
@MainActor enum PlaybackSmoke {
    nonisolated static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("--playback-smoke") }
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
        started = true
        let sampler = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "Paper.MemoryProbe"))
        sampler.schedule(deadline: .now(), repeating: .milliseconds(500))
        sampler.setEventHandler { print("PAPER_MEMORY_MIB: \(memoryMiB())") }
        sampler.resume()
        defer { sampler.cancel() }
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
}
#endif
