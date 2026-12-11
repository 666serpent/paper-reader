import XCTest
import AVFoundation
import AudioToolbox
@testable import ReaderCore

final class NarrationAudioTests: XCTestCase {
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
