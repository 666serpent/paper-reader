import XCTest
import AVFoundation
import AudioToolbox
@testable import ReaderCore
@testable import StillReader

/// Exercise the app's timer, producer and resume path without speaking through
/// the Mac's speakers, opening personal books or requiring downloaded models.
final class SleepTimerTests: XCTestCase {
    @MainActor
    func testExpiryStopsAudioAndResumesFromSavedOffset() async throws {
        var mixer = AudioComponentDescription(componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_MultiChannelMixer,
                                              componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &mixer) != nil else { throw XCTSkip("Requires a native audio host.") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try LibraryRepository(directory: directory)
        let text = "One quiet evening."
        let book = Book(title: "Timer check", chapters: [Chapter(title: "One", blocks: [ReadingBlock(text: text)])])
        try library.save([book])
        let store = ReaderStore(libraryDirectory: directory)
        let cache = SpeechAudioCache(directory: directory.appendingPathComponent("Audio"))
        let worker = SpeechWorker(cacheDirectory: cache.directory)
        let key = await worker.cacheKey(text: text, voice: book.voiceID)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 96_000))
        pcm.frameLength = pcm.frameCapacity
        pcm.floatChannelData![0].initialize(repeating: 0.1, count: Int(pcm.frameLength))
        XCTAssertTrue(cache.store(pcm, metadata: Data("[]".utf8), for: key))

        let audio = NarrationAudio()
        try audio.engine.enableManualRenderingMode(.offline, format: NarrationAudio.format, maximumFrameCount: 4096)
        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 4096))
        let player = SpeechPlayer(worker: worker, audio: audio)
        player.connect(store)
        defer { player.stop(); store.flush() }
        player.load(book.id)
        for attempt in 0...1 {
            player.play()
            for _ in 0..<200 where player.generating { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertNil(player.error)
            XCTAssertTrue(audio.isRunning)
            for _ in 0..<3 { XCTAssertEqual(try audio.engine.renderOffline(4096, to: output), .success) }
            let elapsed = Double(audio.sampleTime) / NarrationAudio.sampleRate
            XCTAssertGreaterThan(elapsed, 0)
            let previous = try library.load().first?.resumeSourceSeconds ?? 0
            if attempt == 0 {
                player.scheduleSleep(after: 0.02)
                player.setSleep(minutes: nil)
                try await Task.sleep(for: .milliseconds(60))
                XCTAssertTrue(player.playing)
                XCTAssertNil(player.sleepUntil)
            }
            player.scheduleSleep(after: 0.02)
            for _ in 0..<200 where player.sleepUntil != nil { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertNil(player.sleepUntil)
            XCTAssertFalse(player.playing)
            XCTAssertFalse(player.generating)
            XCTAssertFalse(audio.isRunning)
            XCTAssertEqual(player.bufferedSeconds, 0)
            player.saveReadingPlace()
            store.flush()
            let saved = try XCTUnwrap(library.load().first?.resumeSourceSeconds)
            XCTAssertEqual(saved, previous + elapsed, accuracy: 0.001)
        }
    }

    @MainActor
    func testNarrationFollowsTheScreenUnlessBackgroundListeningIsOn() async throws {
        var mixer = AudioComponentDescription(componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_MultiChannelMixer,
                                              componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &mixer) != nil else { throw XCTSkip("Requires a native audio host.") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try LibraryRepository(directory: directory), file = directory.appendingPathComponent("library.json")
        let sentences = ["One quiet evening.", "The lamp was lit."]
        let book = Book(title: "Background check", chapters: [Chapter(title: "One", blocks: [ReadingBlock(text: sentences.joined(separator: " "))])])
        try library.save([book])
        let store = ReaderStore(libraryDirectory: directory), setting = store.backgroundListening
        defer { store.backgroundListening = setting }
        store.backgroundListening = false
        let cache = SpeechAudioCache(directory: directory.appendingPathComponent("Audio"))
        let worker = SpeechWorker(cacheDirectory: cache.directory)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 24_000))
        pcm.frameLength = pcm.frameCapacity
        pcm.floatChannelData![0].initialize(repeating: 0.1, count: Int(pcm.frameLength))
        for text in sentences {
            let key = await worker.cacheKey(text: text, voice: book.voiceID)
            XCTAssertTrue(cache.store(pcm, metadata: Data("[]".utf8), for: key))
        }
        let audio = NarrationAudio()
        try audio.engine.enableManualRenderingMode(.offline, format: NarrationAudio.format, maximumFrameCount: 4096)
        let output = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 4096))
        let player = SpeechPlayer(worker: worker, audio: audio)
        player.connect(store); defer { player.stop() }
        player.load(book.id)
        func listen(blocks: Int) async throws {
            for _ in 0..<200 where player.generating { try await Task.sleep(for: .milliseconds(10)) }
            for _ in 0..<blocks { XCTAssertEqual(try audio.engine.renderOffline(4096, to: output), .success) }
        }
        player.play(); try await listen(blocks: 3)
        XCTAssertTrue(player.playing)
        player.setBackground(true)
        XCTAssertFalse(player.playing); XCTAssertFalse(audio.isRunning); XCTAssertEqual(player.bufferedSeconds, 0)
        store.flush()
        XCTAssertEqual(try XCTUnwrap(library.load().first?.resumeSourceSeconds), 12_288.0 / 24_000, accuracy: 0.001)
        // A headphone button must not start it again.
        player.play(); XCTAssertFalse(player.playing)
        player.setBackground(false); player.play(); try await listen(blocks: 1)
        XCTAssertTrue(player.playing); XCTAssertTrue(audio.isRunning)

        store.backgroundListening = true
        player.setBackground(true)
        XCTAssertTrue(player.playing); XCTAssertTrue(audio.isRunning)
        // The next sentence moves the place, but does not save the whole library.
        try await Task.sleep(for: .milliseconds(500))
        let before = try Data(contentsOf: file)
        try await listen(blocks: 4)
        for _ in 0..<200 where player.position.segment == 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(player.position.segment, 1); XCTAssertTrue(player.playing)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(try Data(contentsOf: file), before)
        player.pause(); store.flush()
        XCTAssertEqual(try library.load().first?.position.segment, 1)
    }
}
