import XCTest
import AVFoundation
import AudioToolbox
@testable import ReaderCore

final class NarrationAudioTests: XCTestCase {
    func testStopReleasesOriginalScheduledPCMIncludingAfterSpeedChange() async throws {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_MultiChannelMixer, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &description) != nil else { throw XCTSkip("Run the native ReaderAudioTests scheme for audio-unit checks.") }
        final class Probe: @unchecked Sendable { weak var buffer: AVAudioPCMBuffer? }
        let probe = Probe()
        let audio = try await MainActor.run {
            let audio = NarrationAudio()
            try audio.engine.enableManualRenderingMode(.offline, format: NarrationAudio.format, maximumFrameCount: 4096)
            autoreleasepool {
                let pcm = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 24_000)!
                pcm.frameLength = 24_000
                pcm.floatChannelData![0].initialize(repeating: 0.1, count: 24_000)
                probe.buffer = pcm
                audio.schedule(pcm, at: 0) {}
                audio.rate = 3
            }
            XCTAssertNotNil(probe.buffer, "Queued source is needed for future speed changes")
            audio.stop()
            return audio
        }
        // AVAudioPlayerNode cancellation dispatches completions to the main
        // queue. Give those ownership transfers time to drain after stop.
        for _ in 0..<50 {
            if await MainActor.run(body: { probe.buffer == nil }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        await MainActor.run { XCTAssertNil(probe.buffer); audio.stop() }
    }
    func testHearingLooksAheadAsFarAsSpeechIsPrepared() throws {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_MultiChannelMixer, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &description) != nil else { throw XCTSkip("Run the native ReaderAudioTests scheme for audio-unit checks.") }
        try MainActor.assumeIsolated {
            let audio = NarrationAudio()
            XCTAssertNil(audio.hearing(), "There is no clock before playback")
            audio.rate = 2
            try audio.engine.enableManualRenderingMode(.offline, format: NarrationAudio.format, maximumFrameCount: 4096)
            for sentence in 0..<2 {
                let pcm = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 24_000)!
                pcm.frameLength = 24_000
                for index in 0..<24_000 { pcm.floatChannelData![0][index] = 0.2 * sin(Float(index) * 2 * .pi * 220 / 24_000) }
                audio.schedule(pcm, at: Int64(sentence * 24_000)) {}
            }
            try audio.play()
            let output = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 4096)!
            for _ in 0..<2 { XCTAssertEqual(try audio.engine.renderOffline(4096, to: output), .success) }
            let hearing = try XCTUnwrap(audio.hearing())
            XCTAssertEqual(try XCTUnwrap(hearing(0)), audio.sampleTime, accuracy: 240)
            // At double speed a quarter of a second covers twice the source.
            XCTAssertEqual(try XCTUnwrap(hearing(0.25)), audio.sampleTime + 12_000, accuracy: 480)
            XCTAssertNil(hearing(5), "Nothing is prepared that far")
            audio.stop()
            XCTAssertNil(audio.hearing())
        }
    }
    func testResumeExcerptCutsAtTheOriginalAudioTimestampWithoutChangingSource() throws {
        try MainActor.assumeIsolated {
            let pcm = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 48_000)!
            pcm.frameLength = 48_000
            for index in 0..<48_000 { pcm.floatChannelData![0][index] = Float(index) / 48_000 }
            let cut = SpeechAudioExcerpt.cut(pcm, from: 0.25)
            XCTAssertEqual(cut.offset, 0.25, accuracy: 1 / 24_000)
            XCTAssertEqual(cut.buffer.frameLength, 42_000)
            XCTAssertEqual(cut.buffer.floatChannelData![0][0], pcm.floatChannelData![0][6_000])
            XCTAssertEqual(pcm.frameLength, 48_000)
            XCTAssertEqual(SpeechAudioExcerpt.cut(pcm, from: .nan).buffer.frameLength, 48_000)
            XCTAssertEqual(SpeechAudioExcerpt.cut(pcm, from: 1000).buffer.frameLength, 1)
        }
    }

    func testBackgroundTempoAcceptsOnlyTheLatestSpeedAndCompletesOnce() async throws {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_MultiChannelMixer, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &description) != nil else { throw XCTSkip("Run the native ReaderAudioTests scheme for audio-unit checks.") }
        let completed = expectation(description: "Latest generation completed once")
        completed.assertForOverFulfill = true
        let audio = try await MainActor.run {
            let audio = NarrationAudio()
            audio.synchronousOfflineProcessing = false
            audio.onError = { XCTFail($0.localizedDescription) }
            try audio.engine.enableManualRenderingMode(.offline, format: NarrationAudio.format, maximumFrameCount: 4096)
            let pcm = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 72_000)!
            pcm.frameLength = 72_000
            for index in 0..<72_000 { pcm.floatChannelData![0][index] = 0.2 * sin(Float(index) * 2 * .pi * 220 / 24_000) }
            audio.schedule(pcm, at: 0) { completed.fulfill() }
            try audio.play()
            audio.rate = 3
            audio.rate = 2
            return audio
        }
        // Yield the main actor so the production conversion queue can deliver
        // its prepared PCM, exactly as it does while the UI handles touches.
        try await Task.sleep(nanoseconds: 250_000_000)
        await MainActor.run {
            let output = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 4096)!
            do {
                for _ in 0..<14 { XCTAssertEqual(try audio.engine.renderOffline(4096, to: output), .success) }
                XCTAssertEqual(audio.sampleTime, 72_000, accuracy: 240)
                audio.rate = 4 // Change at EOF before queued callbacks run.
            } catch { XCTFail(error.localizedDescription) }
        }
        await fulfillment(of: [completed], timeout: 2)
        await MainActor.run { audio.stop() }
    }

    func testSpeechTempoPreservesPitchAndDurationThroughFiveTimes() throws {
        let step = 2.0 * Double.pi * 220.0 / 24_000.0
        let input: [Float] = (0..<72_000).map { Float(0.3 * sin(Double($0) * step)) }
        for rate: Float in [0.5, 1, 1.3, 2, 3, 5] {
            let output = try SpeechTempo.samples(input, rate: rate)
            XCTAssertTrue(output.allSatisfy(\.isFinite))
            XCTAssertEqual(Double(output.count) / 24_000, 3 / Double(rate), accuracy: 0.045)
            let window = Array(output.dropFirst(2400).dropLast(2400))
            let crossings = zip(window, window.dropFirst()).filter { $0 <= 0 && $1 > 0 }.count
            XCTAssertEqual(Double(crossings) * 24_000 / Double(window.count), 220, accuracy: 4, "Pitch changed at \(rate)x")
            if rate == 1 { XCTAssertEqual(output, input, "Normal speed must bypass tempo processing") }
        }
    }

    func testLiveSpeedChangeKeepsSourcePositionAndReschedulesUnplayedAudio() throws {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_MultiChannelMixer, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &description) != nil else { throw XCTSkip("Run the native ReaderAudioTests scheme for audio-unit checks.") }
        try MainActor.assumeIsolated {
            let audio = NarrationAudio()
            defer { audio.stop() }
            var failures: [String] = []
            audio.onError = { failures.append($0.localizedDescription) }
            try audio.engine.enableManualRenderingMode(.offline, format: NarrationAudio.format, maximumFrameCount: 4096)
            for sentence in 0..<3 {
                let pcm = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 24_000)!
                pcm.frameLength = 24_000
                for index in 0..<24_000 { pcm.floatChannelData![0][index] = 0.2 * sin(Float(index) * 2 * .pi * 220 / 24_000) }
                audio.schedule(pcm, at: Int64(sentence * 24_000)) {}
            }
            try audio.play()
            let output = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 4096)!
            for _ in 0..<3 { XCTAssertEqual(try audio.engine.renderOffline(4096, to: output), .success) }
            let before = audio.sampleTime
            XCTAssertGreaterThan(before, 0)
            audio.rate = 3
            XCTAssertEqual(audio.sampleTime, before, accuracy: 240)
            var last = before
            for _ in 0..<8 {
                XCTAssertEqual(try audio.engine.renderOffline(4096, to: output), .success)
                XCTAssertGreaterThanOrEqual(audio.sampleTime, last)
                last = audio.sampleTime
            }
            XCTAssertEqual(last, 72_000, accuracy: 240)
            XCTAssertTrue(failures.isEmpty, "\(failures)")
        }
    }

    func testPauseStopsTheHardwareAndResumesAtTheSameSample() throws {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Mixer, componentSubType: kAudioUnitSubType_MultiChannelMixer, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &description) != nil else { throw XCTSkip("Run the native ReaderAudioTests scheme for audio-unit checks.") }
        try MainActor.assumeIsolated {
            let audio = NarrationAudio()
            defer { audio.stop() }
            try audio.engine.enableManualRenderingMode(.offline, format: NarrationAudio.format, maximumFrameCount: 4096)
            let pcm = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 48_000)!
            pcm.frameLength = 48_000
            for index in 0..<48_000 { pcm.floatChannelData![0][index] = Float(index) / 48_000 }
            audio.schedule(pcm, at: 0) {}
            let output = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 4096)!
            var heard: [Float] = []
            for _ in 0..<3 {
                try audio.play()
                XCTAssertTrue(audio.isRunning)
                XCTAssertEqual(try audio.engine.renderOffline(4096, to: output), .success)
                heard += UnsafeBufferPointer(start: output.floatChannelData![0], count: 4096)
                audio.pause()
                XCTAssertFalse(audio.isRunning)
                XCTAssertEqual(audio.sampleTime, Int64(heard.count))
                audio.pause()
                XCTAssertEqual(audio.sampleTime, Int64(heard.count))
            }
            for (index, value) in heard.enumerated() { XCTAssertEqual(value, Float(index) / 48_000, accuracy: 0.0001) }
        }
    }

    func testScheduledSentencesHaveNoSilentBoundaryAtNormalAndFastRates() throws {
        var description = AudioComponentDescription(componentType: kAudioUnitType_FormatConverter, componentSubType: kAudioUnitSubType_NewTimePitch, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &description) != nil else {
            throw XCTSkip("Apple audio units are unavailable in this test host. Run the native ReaderAudioTests scheme in Xcode.")
        }
        // XCTest invokes synchronous cases on the main thread. Avoid its
        // asynchronous invocation shim while testing synchronous offline audio.
        try MainActor.assumeIsolated { try Self.checkRenderedAudio() }
    }
    @MainActor private static func checkRenderedAudio() throws {
        for rate: Float in [0.5, 1, 1.3, 5] {
            let audio = NarrationAudio()
            let format = NarrationAudio.format
            try audio.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
            audio.rate = rate
            for sentence in 0..<3 {
                let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24_000)!
                pcm.frameLength = 24_000
                for index in 0..<24_000 {
                    pcm.floatChannelData![0][index] = 0.2 * sin(Float(index) * 2 * .pi * 220 / 24_000)
                }
                audio.schedule(pcm, at: Int64(sentence * 24_000)) {}
            }
            try audio.play()
            let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
            let duration = 3.0 / Double(rate)
            var samples: [Float] = []
            let frames = Int((duration + 0.5) * 24_000)
            var retries = 0
            while samples.count < frames {
                let count = AVAudioFrameCount(min(4096, frames - samples.count))
                let status = try audio.engine.renderOffline(count, to: output)
                if status == .cannotDoInCurrentContext {
                    retries += 1
                    XCTAssertLessThan(retries, 20)
                    if retries >= 20 { break }
                    continue
                }
                XCTAssertEqual(status, .success)
                guard status == .success else { break }
                samples.append(contentsOf: UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
            }
            XCTAssertTrue(samples.allSatisfy(\.isFinite))
            // Ignore time-pitch startup/tail latency. Every 20 ms window through
            // both sentence joins must contain sound, even at 5x.
            let start = Int(0.18 * 24_000)
            let end = min(samples.count, Int((duration - 0.08) * 24_000))
            var silent: [Int] = []
            if end > start + 480 {
                for index in stride(from: start, to: end - 480, by: 480) {
                    let rms = sqrt(samples[index..<(index + 480)].reduce(0) { $0 + $1 * $1 } / 480)
                    if rms < 0.01 { silent.append(index) }
                }
            }
            XCTAssertTrue(silent.isEmpty, "Silent gaps at \(rate)x: \(silent)")
            // A 5x selection must actually shorten output, rather than clamp to 2x.
            if rate == 5 {
                let late = samples.suffix(2400)
                XCTAssertLessThan(late.reduce(0) { $0 + abs($1) } / Float(late.count), 0.005)
            }
            audio.stop(); audio.engine.stop()
        }
    }

    func testAmbienceLoopsWithoutChangingPitchAtFiveTimesSpeechSpeed() throws {
        var description = AudioComponentDescription(componentType: kAudioUnitType_FormatConverter, componentSubType: kAudioUnitSubType_NewTimePitch, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard AudioComponentFindNext(nil, &description) != nil else { throw XCTSkip("Run the native ReaderAudioTests scheme for audio-unit checks.") }
        try MainActor.assumeIsolated {
            for rate: Float in [1, 5] {
                let audio = NarrationAudio()
                defer { audio.stop() }
                let format = NarrationAudio.format
                try audio.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
                audio.rate = rate
                let loop = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
                loop.frameLength = 4800
                for index in 0..<4800 { loop.floatChannelData![0][index] = 0.2 * sin(Float(index) * 2 * .pi * 480 / 24_000) }
                audio.configureAmbience(loop, volume: 0.5)
                try audio.previewAmbience()
                let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
                var samples: [Float] = []
                for _ in 0..<12 {
                    let status = try audio.engine.renderOffline(4096, to: output)
                    XCTAssertEqual(status, .success)
                    guard status == .success else { break }
                    samples.append(contentsOf: UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
                }
                XCTAssertGreaterThan(samples.count, 30_000)
                let window = Array(samples.dropFirst(4800).prefix(24_000))
                let crossings = zip(window, window.dropFirst()).filter { $0 <= 0 && $1 > 0 }.count
                XCTAssertEqual(Double(crossings), 480, accuracy: 3, "Ambience pitch changed at \(rate)x")
                for start in stride(from: 0, to: max(0, window.count - 480), by: 480) {
                    XCTAssertGreaterThan(window[start..<(start + 480)].reduce(0) { $0 + abs($1) }, 1)
                }
            }
        }
    }

    func testRepeatedSentencesKeepDistinctUnicodeSourceRanges() {
        let text = "📖 Café time. Café time."
        let chapter = Chapter(title: "Test", blocks: [ReadingBlock(text: text)])
        let segments = SpeechSegment.make(from: chapter)
        XCTAssertEqual(segments.count, 2)
        XCTAssertGreaterThan(segments[1].textRange.location, segments[0].textRange.location)
        for segment in segments {
            XCTAssertEqual((text as NSString).substring(with: segment.textRange), segment.text)
        }
    }
}

final class SpeechAudioCacheTests: XCTestCase {
    private func buffer() -> AVAudioPCMBuffer {
        let value = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: 1_000)!
        value.frameLength = 1_000
        value.floatChannelData![0].initialize(repeating: 0.25, count: 1_000)
        return value
    }
    private func directory() throws -> URL {
        let value = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: value, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: value) }
        return value
    }
    func testEvictionUsesLastAccessAndKeepsAudioMetadataTogether() throws {
        let path = try directory(), pcm = buffer(), metadata = Data("[]".utf8)
        let initial = SpeechAudioCache(directory: path, minimumFreeBytes: 0)
        XCTAssertTrue(initial.store(pcm, metadata: metadata, for: "a"))
        let one = initial.byteCount
        let cache = SpeechAudioCache(directory: path, maximumBytes: one * 2 + 10, targetBytes: one * 2, minimumFreeBytes: 0)
        XCTAssertTrue(cache.store(pcm, metadata: metadata, for: "b"))
        cache.touch("b", at: Date(timeIntervalSince1970: 1))
        cache.touch("a", at: Date(timeIntervalSince1970: 2))
        XCTAssertTrue(cache.store(pcm, metadata: metadata, for: "c"))
        XCTAssertNotNil(cache.entry(for: "a")); XCTAssertNil(cache.entry(for: "b")); XCTAssertNotNil(cache.entry(for: "c"))
        XCTAssertLessThanOrEqual(cache.byteCount, one * 2)
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: path.path))
        XCTAssertEqual(names, ["a.wav", "a.json", "c.wav", "c.json"])
        XCTAssertEqual(pcm.floatChannelData![0][0], 0.25)
    }
    func testStoredSpeechIsCompactAccurateAndStaysWithinTheLimit() throws {
        let path = try directory(), pcm = buffer()
        for index in 0..<1_000 { pcm.floatChannelData![0][index] = sin(Float(index) / 7) * 0.9 }
        let cache = SpeechAudioCache(directory: path, maximumBytes: 30_000, targetBytes: 20_000, minimumFreeBytes: 0)
        for index in 0..<20 {
            XCTAssertTrue(cache.store(pcm, metadata: Data("[]".utf8), for: "s\(index)"))
            XCTAssertLessThanOrEqual(cache.byteCount, 30_000)
        }
        let file = try AVAudioFile(forReading: XCTUnwrap(cache.entry(for: "s19")).audio)
        XCTAssertEqual(file.fileFormat.streamDescription.pointee.mBitsPerChannel, 16)
        let read = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1_000)!
        try file.read(into: read)
        XCTAssertEqual(read.frameLength, 1_000)
        for index in 0..<1_000 { XCTAssertEqual(read.floatChannelData![0][index], pcm.floatChannelData![0][index], accuracy: 1.0 / 32_000) }
    }
    func testIncompleteEntriesAndAbandonedWritesAreRepaired() throws {
        let path = try directory()
        for name in ["orphan.wav", "missing.json", ".partial-test.wav"] { try Data([1]).write(to: path.appendingPathComponent(name)) }
        let cache = SpeechAudioCache(directory: path, minimumFreeBytes: 0)
        XCTAssertEqual(cache.trim(), 0)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: path.path).isEmpty)
        XCTAssertNil(cache.entry(for: "../outside"))
    }
    func testCacheWriteFailureIsNonfatalAndClearIsRepeatable() throws {
        let path = try directory(), pcm = buffer()
        let blocked = path.appendingPathComponent("file")
        try Data([1]).write(to: blocked)
        let cache = SpeechAudioCache(directory: blocked, minimumFreeBytes: 0)
        XCTAssertFalse(cache.store(pcm, metadata: Data(), for: "a"))
        XCTAssertEqual(pcm.frameLength, 1_000)
        let empty = SpeechAudioCache(directory: path.appendingPathComponent("empty"), minimumFreeBytes: 0)
        XCTAssertNoThrow(try empty.clear()); XCTAssertNoThrow(try empty.clear())
    }
    func testDiskPressureCanRemoveDisposableAudioWithoutChangingPCM() throws {
        let path = try directory(), pcm = buffer()
        let initial = SpeechAudioCache(directory: path, minimumFreeBytes: 0)
        XCTAssertTrue(initial.store(pcm, metadata: Data("[]".utf8), for: "a"))
        let pressured = SpeechAudioCache(directory: path, minimumFreeBytes: 1_000_000, availableCapacity: { 0 })
        XCTAssertEqual(pressured.trim(), 0); XCTAssertNil(pressured.entry(for: "a"))
        XCTAssertEqual(pcm.floatChannelData![0][999], 0.25)
    }
}
