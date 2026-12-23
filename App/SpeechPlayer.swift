import Foundation
import AVFoundation
import MediaPlayer
import CryptoKit
import CoreML
import KokoroCoreML
import ReaderCore

struct RenderedSpeech: @unchecked Sendable {
    // Ownership transfers after rendering; scheduled PCM is never mutated.
    let buffer: AVAudioPCMBuffer
    let words: [WordTiming]
    var sourceOffset: Double = 0
    func excerpt(from seconds: Double, firstCharacter: Int? = nil) -> RenderedSpeech {
        let slice = SpeechAudioExcerpt.cut(buffer, from: seconds)
        let remaining = words.filter { word in
            word.end > slice.offset && firstCharacter.map { word.location >= $0 } != false
        }.map {
            WordTiming(location: $0.location, length: $0.length, start: max(0, $0.start - slice.offset), end: max(0, $0.end - slice.offset))
        }
        return RenderedSpeech(buffer: slice.buffer, words: remaining, sourceOffset: sourceOffset + slice.offset)
    }
    var duration: Double { Double(buffer.frameLength) / 24_000 }
}

actor SpeechWorker {
    private var engine: KokoroEngine?
    private var idleUnload: Task<Void, Never>?
    /// Set in the background, where iOS 27 keeps the Neural Engine to itself,
    /// and after it has turned a request down.
    private var processorOnly = false
    private var computeUnits: MLComputeUnits {
        #if targetEnvironment(simulator)
        return .cpuOnly
        #else
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--speech-cpu-only") { return .cpuOnly }
        #endif
        return .cpuAndNeuralEngine
        #endif
    }
    private func scheduleIdleUnload() {
        idleUnload?.cancel()
        idleUnload = Task { [weak self] in
            // Longer than the pause between two sentences, so that slow
            // narration does not reopen the models for each of them.
            do { try await Task.sleep(for: .seconds(180)) } catch { return }
            await self?.releaseIfStillIdle()
        }
    }
    private func releaseIfStillIdle() {
        // A new synthesis can cancel the timer after its sleep has ended
        // but before it can enter this actor. Keep the newly used models.
        guard !Task.isCancelled else { return }
        releaseModels()
    }
    func releaseModels() {
        idleUnload?.cancel(); idleUnload = nil
        engine = nil
    }
    func setBackground(_ background: Bool) {
        processorOnly = false
        #if os(iOS)
        if #available(iOS 27, *) { processorOnly = background }
        #endif
    }
    let directory: URL
    let cache: URL
    private let diskCache: SpeechAudioCache
    init(cacheDirectory: URL? = nil) {
        #if SWIFT_PACKAGE
        directory = Bundle.module.url(forResource: "Models", withExtension: nil)!
        #else
        directory = Bundle.main.url(forResource: "Models", withExtension: nil)!
        #endif
        var cacheFolder = "StillReader/Audio"
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--memory-profile") { cacheFolder = "StillReader/ProfileAudio" }
        #endif
        cache = cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(cacheFolder)
        diskCache = SpeechAudioCache(directory: cache)
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    }
    /// - Parameter waiting: the listener has nothing to hear until this is done.
    func render(text: String, voice: String, waiting: Bool = false) throws -> RenderedSpeech {
        return try autoreleasepool { try renderPooled(text: text, voice: voice, waiting: waiting) }
    }
    func cacheKey(text: String, voice: String) -> String {
        // Speed is applied by the audio engine, so changing it reuses every buffer.
        SHA256.hash(data: Data("aligned-v5-\(computeUnits.rawValue)|\(voice)|\(text)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private func openEngine() throws -> KokoroEngine {
        if let engine { return engine }
        let opened = try KokoroEngine(modelDirectory: directory, computeUnits: computeUnits)
        engine = opened
        return opened
    }
    private func synthesize(_ text: String, voice: String, waiting: Bool) throws -> SynthesisResult {
        let engine = try openEngine()
        engine.use(processorOnly ? .cpuOnly : computeUnits)
        do {
            // The efficiency cores keep up easily unless they do all the work.
            return try engine.synthesize(text: text, voice: voice, speed: 1, quality: waiting || processorOnly ? .userInitiated : .utility)
        } catch {
            guard !(error is KokoroError), !processorOnly, computeUnits != .cpuOnly else { throw error }
            // For example, the app has just left the screen. Go on without the
            // Neural Engine until the app comes back to the front.
            try Task.checkCancellation()
            processorOnly = true
            return try synthesize(text, voice: voice, waiting: waiting)
        }
    }
    private static let installedVersion = "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "")|\(ProcessInfo.processInfo.operatingSystemVersionString)"
    var neuralEnginePrepared: Bool {
        computeUnits == .cpuOnly || UserDefaults.standard.string(forKey: "neuralEnginePrepared") == Self.installedVersion
    }
    /// Lets iOS translate the models for this device's Neural Engine once per
    /// installed version, so that the first Play does not wait for it.
    func prepareNeuralEngine() async {
        for step in 0..<KokoroEngine.openingSteps {
            guard !processorOnly else { return }
            do { try openEngine().openModels(step: step) } catch { return }
            // Give a waiting sentence its turn.
            await Task.yield()
        }
        UserDefaults.standard.set(Self.installedVersion, forKey: "neuralEnginePrepared")
        scheduleIdleUnload()
    }
    private func renderPooled(text: String, voice: String, waiting: Bool) throws -> RenderedSpeech {
        try Task.checkCancellation()
        let key = cacheKey(text: text, voice: voice)
        if let entry = diskCache.entry(for: key) {
            do {
                let words = try JSONDecoder().decode([WordTiming].self, from: Data(contentsOf: entry.metadata))
                let file = try AVAudioFile(forReading: entry.audio)
                let sourceLength = (text as NSString).length
                let duration = Double(file.length) / file.processingFormat.sampleRate
                guard words.allSatisfy({ $0.location >= 0 && $0.length > 0 && $0.location <= sourceLength && $0.length <= sourceLength - $0.location && $0.start.isFinite && $0.end.isFinite && $0.start >= 0 && $0.end > $0.start && $0.end <= duration + 0.05 }) else { throw CocoaError(.fileReadCorruptFile) }
                guard file.length > 0, file.length <= 24_000 * 300,
                      file.processingFormat.sampleRate == 24_000, file.processingFormat.channelCount == 1,
                      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { throw CocoaError(.fileReadCorruptFile) }
                try file.read(into: buffer)
                guard let samples = buffer.floatChannelData, buffer.frameLength > 0,
                      UnsafeBufferPointer(start: samples[0], count: Int(buffer.frameLength)).allSatisfy(\.isFinite) else { throw CocoaError(.fileReadCorruptFile) }
                diskCache.touch(key)
                return RenderedSpeech(buffer: buffer, words: words)
            } catch { diskCache.remove(key) }
        }
        // Cache hits must not extend model residency. Only real synthesis
        // cancels/restarts this timer; cached PCM needs no model instances.
        idleUnload?.cancel()
        defer { scheduleIdleUnload() }
        #if DEBUG
        if PlaybackSmoke.enabled { print("PAPER_RENDER_START: voice=\(voice), characters=\(text.count), memoryMiB=\(PlaybackSmoke.memoryMiB())") }
        #endif
        let result = try synthesize(text, voice: voice, waiting: waiting)
        #if DEBUG
        if PlaybackSmoke.enabled { print("PAPER_RENDER_END: seconds=\(result.duration), memoryMiB=\(PlaybackSmoke.memoryMiB())") }
        #endif
        try Task.checkCancellation()
        // Standalone markup/emoji can have no encodable phonemes. Advance over
        // those segments without asking Core ML to predict [BOS, EOS].
        let samples = result.tokenCount == 0 ? [Float](repeating: 0, count: 480) : result.samples
        guard !samples.isEmpty, samples.allSatisfy(\.isFinite), result.tokenCount == 0 || samples.contains(where: { abs($0) > 0.00001 }) else {
            throw NSError(domain: "Still", code: 1, userInfo: [NSLocalizedDescriptionKey: "The voice produced no usable audio. Try another voice."])
        }
        let buffer = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { source in buffer.floatChannelData![0].update(from: source.baseAddress!, count: source.count) }
        if let metadata = try? JSONEncoder().encode(result.wordTimings) { diskCache.store(buffer, metadata: metadata, for: key) }
        return RenderedSpeech(buffer: buffer, words: result.wordTimings)
    }
    func prepare() throws {
        #if DEBUG
        // Reuse a single disposable directory instead of leaving a cold cache
        // behind on every run. Only the diagnostic cache can be reset here.
        if ProcessInfo.processInfo.arguments.contains("--memory-profile"), cache.lastPathComponent == "ProfileAudio" {
            try diskCache.clear()
        }
        #endif
        // Sentences from the previous speech model are never read again.
        if UserDefaults.standard.integer(forKey: "speechCacheVersion") != 5 {
            try diskCache.clear()
            UserDefaults.standard.set(5, forKey: "speechCacheVersion")
        }
        // Opening the library needs no ML models. Load lazily on the first
        // uncached sentence; cached narration can play without loading them.
    }
    func clear() throws {
        try diskCache.clear()
    }
    func cacheBytes() -> Int64 {
        diskCache.byteCount
    }
}

struct ReadingSpeechSample {
    let character: Double
    let word: NSRange?
    var seconds: Double = 0
    var sourceOffset: Int = 0
    var timedWords: [ReadingTimedWord] = []
}

@MainActor final class SpeechPlayer: ObservableObject {
    @Published var bookID: UUID?
    var position: ReadingPosition {
        get { place }
        set { objectWillChange.send(); place = newValue }
    }
    /// Assigned directly when the change is not visible on the page.
    private var place = ReadingPosition()
    @Published var playing = false
    @Published var generating = false
    @Published var previewing: String?
    @Published var error: String?
    @Published var sleepUntil: Date?
    @Published var cacheBytes: Int64 = 0
    @Published private(set) var ambiencePreviewing = false
    /// The first launch of an installed version prepares the speech models.
    @Published private(set) var settingUpSpeech = false
    private var inBackground = false
    private var audioSessionActive = false
    /// Narration belongs to the visible app unless background listening is on.
    private var suspended: Bool { inBackground && store?.backgroundListening != true }
    private var ambienceTask: Task<Void, Never>?
    private var ambiencePreviewTask: Task<Void, Never>?
    // Sampled by the native paragraph during playback. Publishing each word
    // invalidated the entire SwiftUI reader while it was also scrolling.
    private(set) var activeWordRange: NSRange?
    private(set) var activeCharacterPosition: Double?
    private(set) var bufferedSeconds: Double = 0
    @Published private(set) var readingEstimate = ListeningEstimate()
    let worker: SpeechWorker
    private let audio: NarrationAudio
    private weak var store: ReaderStore?
    private var producer: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var clock: Timer?
    private var session = UUID()
    private var segmentCache = SpeechSegmentCache()
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var configurationObserver: NSObjectProtocol?
    private var memoryObserver: NSObjectProtocol?
    private struct Prepared {
        let position: ReadingPosition
        let segment: SpeechSegment
        let speech: RenderedSpeech
        let timedWords: [ReadingTimedWord]
        init(position: ReadingPosition, segment: SpeechSegment, speech: RenderedSpeech) {
            self.position = position; self.segment = segment; self.speech = speech
            timedWords = speech.words.map { ReadingTimedWord(range: $0.range, start: $0.start, end: $0.end) }
        }
    }
    private struct Scheduled {
        let item: Prepared
        let start: Int64
        var end: Int64 { start + Int64(item.speech.buffer.frameLength) }
    }
    private var prepared: [Prepared] = []
    private var scheduled: [Scheduled] = []
    private var pendingStartCharacter: Int?
    private var pendingSourceOffset: Double = 0
    private var renderCursor: ReadingPosition?
    private var nextFrame: Int64 = 0
    private var nodeStarted = false
    private var lastSample: Int64 = 0
    private var metrics: ReadingMetrics?
    private var metricsBookID: UUID?
    private var metricsVoice: String?
    private var calibrationWords = 0
    private var calibrationSeconds: Double = 0
    private var countedFrame: Int64 = 0
    private var pendingListeningSeconds: Double = 0
    private var pacesChanged = false
    private var paceSnapshots: [String: BookPaceSnapshot] = {
        guard let data = UserDefaults.standard.data(forKey: "bookPaceSnapshots") else { return [:] }
        return (try? JSONDecoder().decode([String: BookPaceSnapshot].self, from: data)) ?? [:]
    }()
    private var snapshotKey: String { "\(bookID?.uuidString ?? "")|\(book?.voiceID ?? "")" }
    private var voicePaces: [String: VoicePace] = {
        guard let data = UserDefaults.standard.data(forKey: "measuredVoicePaces"),
              let value = try? JSONDecoder().decode([String: VoicePace].self, from: data) else { return [:] }
        return value
    }()

    init(worker: SpeechWorker = SpeechWorker(), audio: NarrationAudio? = nil) {
        self.worker = worker
        self.audio = audio ?? NarrationAudio()
    }

    func connect(_ store: ReaderStore) {
        guard self.store == nil else { return }; self.store = store
        audio.onError = { [weak self] error in self?.fail(error) }
        updateAmbience()
        configurationObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.nodeStarted, !self.audio.isRunning else { return }
                #if DEBUG
                if PlaybackSmoke.enabled { print("PAPER_AUDIO_EVENT: configuration changed; preparing explicit resume") }
                #endif
                // A hardware format change invalidates scheduled node buffers.
                // Keep the place and prepare it again for an explicit resume.
                self.stop(preservingPlace: true); self.renderCursor = self.validPosition(self.position); self.fillBuffer()
            }
        }
        #if os(iOS)
        memoryObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.segmentCache.removeAll()
                // The worker serializes this after any active prediction.
                // Queued PCM and source position remain owned by the player.
                await self.worker.releaseModels()
            }
        }
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.play() }; return .success }
        center.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(1) }; return .success }
        center.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-1) }; return .success }
        interruptionObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in
            #if DEBUG
            if PlaybackSmoke.enabled { print("PAPER_AUDIO_EVENT: session interruption") }
            #endif
            self?.pause()
        } }
        routeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt, AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            Task { @MainActor in self?.pause() }
        }
        #endif
    }
    func prepareNeuralEngine() async {
        guard await !worker.neuralEnginePrepared, !settingUpSpeech else { return }
        settingUpSpeech = true
        await worker.prepareNeuralEngine()
        settingUpSpeech = false
    }
    /// Without background listening, leaving the app or locking the screen ends
    /// narration and returns the speech models' memory.
    func setBackground(_ background: Bool) {
        guard background != inBackground else { return }
        let returning = suspended
        inBackground = background
        let leaving = suspended
        if leaving {
            // Like the sleep timer, keep the exact place and nothing else.
            stop(preservingPlace: true)
            #if os(iOS)
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            if audioSessionActive { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
            audioSessionActive = false
            #endif
        } else if returning {
            renderCursor = validPosition(position)
            updateNowPlaying(); fillBuffer()
        }
        Task {
            await worker.setBackground(background)
            if leaving { await worker.releaseModels() }
            if !background { await prepareNeuralEngine() }
        }
    }
    var book: Book? { bookID.flatMap { store?.book($0) } }
    var chapter: Chapter? {
        guard let book, book.chapters.indices.contains(position.chapter) else { return nil }; return book.chapters[position.chapter]
    }
    private func segments(in chapter: Int) -> [SpeechSegment] {
        guard let book, book.chapters.indices.contains(chapter) else { return [] }
        return segmentCache.segments(for: book.chapters[chapter])
    }
    var segments: [SpeechSegment] { segments(in: position.chapter) }
    var activeBlockID: UUID? {
        let current = segments
        return current.indices.contains(position.segment) ? current[position.segment].blockID : nil
    }
    var speed: Float { book?.speed ?? 1 }
    private func validPosition(_ proposed: ReadingPosition) -> ReadingPosition? {
        guard let book else { return nil }
        var value = proposed
        while book.chapters.indices.contains(value.chapter) {
            if segments(in: value.chapter).indices.contains(value.segment) { return value }
            value.chapter += 1; value.segment = 0
        }
        return nil
    }
    private func successor(_ current: ReadingPosition) -> ReadingPosition? {
        validPosition(ReadingPosition(chapter: current.chapter, segment: current.segment + 1))
    }
    func load(_ id: UUID) {
        guard bookID != id || previewing != nil, let book = store?.book(id) else { return }
        stop(); segmentCache.removeAll(); bookID = id; position = book.position
        position = validPosition(position) ?? ReadingPosition()
        pendingSourceOffset = max(0, book.resumeSourceSeconds ?? 0)
        renderCursor = validPosition(position)
        prepareMetrics()
        audio.rate = speed
        updateNowPlaying()
        // Prepare the opening sentences, so that Play begins at once.
        fillBuffer()
    }
    func toggle() { playing ? pause() : play() }
    private func activateAudio() throws {
        #if os(iOS)
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        // Fewer, longer render cycles. Nothing here needs a short latency.
        try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(0.04)
        try AVAudioSession.sharedInstance().setActive(true)
        audioSessionActive = true
        #endif
    }
    func play() {
        ambiencePreviewing = false; ambiencePreviewTask?.cancel()
        guard !playing, !suspended, let current = book else { return }
        if previewing != nil { stop(); renderCursor = validPosition(position) }
        if current.finished {
            stop(); position = ReadingPosition(); renderCursor = validPosition(position)
            store?.update(current.id) { $0.finished = false }
        }
        do { try activateAudio() } catch { self.error = error.localizedDescription; return }
        audio.rate = speed
        playing = true
        if nodeStarted, !scheduled.isEmpty {
            do { try audio.play(); startClock() } catch { fail(error) }
        } else {
            if renderCursor == nil && prepared.isEmpty { renderCursor = validPosition(position) }
            generating = true
            tryBeginPlayback()
        }
        fillBuffer(); refreshReadingEstimate(); updateNowPlaying()
    }
    func pause() {
        tick()
        ambiencePreviewing = false; ambiencePreviewTask?.cancel()
        if previewing != nil { stop(); return }
        countListening(through: audio.sampleTime)
        flushListening()
        playing = false; generating = false; audio.pause(); stopClock()
        savePosition(); updateNowPlaying()
        refreshReadingEstimate()
        // A paused book keeps a small reserve ready for its next Play.
        fillBuffer()
    }
    func stop(preservingPlace: Bool = false) {
        tick()
        let resumeOffset = preservingPlace ? elapsedSourceSeconds : 0
        savePosition()
        countListening(through: audio.sampleTime)
        flushListening()
        ambiencePreviewing = false; ambiencePreviewTask?.cancel()
        session = UUID(); producer?.cancel(); producer = nil; previewTask?.cancel(); previewTask = nil
        playing = false; generating = false; previewing = nil
        audio.stop(); stopClock(); prepared.removeAll(); scheduled.removeAll()
        nodeStarted = false; nextFrame = 0; lastSample = 0; countedFrame = 0; renderCursor = nil
        pendingSourceOffset = resumeOffset
        if !preservingPlace {
            pendingStartCharacter = nil
            activeWordRange = nil
            activeCharacterPosition = nil
        }
        bufferedSeconds = 0; updateNowPlaying()
        refreshReadingEstimate()
    }
    func seek(chapter: Int, segment: Int, autoplay: Bool? = nil) {
        let resume = autoplay ?? playing
        stop(); position = validPosition(ReadingPosition(chapter: chapter, segment: max(0, segment))) ?? ReadingPosition()
        renderCursor = validPosition(position); savePosition()
        if let id = bookID { store?.update(id) { $0.finished = false } }
        refreshReadingEstimate(); fillBuffer(); if resume { play() }
    }
    func readBlock(_ id: UUID) {
        guard let index = segments.firstIndex(where: { $0.blockID == id }) else { return }
        seek(chapter: position.chapter, segment: index, autoplay: true)
    }
    func readWord(in blockID: UUID, at character: Int) {
        guard !playing, let index = segments.firstIndex(where: { $0.blockID == blockID && NSLocationInRange(character, $0.textRange) }) else { return }
        let target = segments[index]
        stop(); position = ReadingPosition(chapter: position.chapter, segment: index)
        pendingStartCharacter = character - target.textRange.location
        activeCharacterPosition = Double(character)
        renderCursor = validPosition(position)
        if let id = bookID { store?.update(id) { $0.finished = false } }
        savePosition(); fillBuffer(); play()
    }
    /// Queried directly by the display link, without publishing whole-reader
    /// SwiftUI updates at the display's refresh rate.
    func readingSample(in blockID: UUID, lookAhead: TimeInterval = 0) -> ReadingSpeechSample? {
        let frame = audio.presentationSampleTime(after: lookAhead)
        // The last sentence stays current until its completion arrives.
        guard playing, nodeStarted, let item = scheduled.first(where: { frame < $0.end }) ?? scheduled.last else {
            guard activeBlockID == blockID, let character = activeCharacterPosition else { return nil }
            return ReadingSpeechSample(character: character, word: activeWordRange)
        }
        let segment = item.item.segment
        guard segment.blockID == blockID else { return nil }
        let seconds = Double(min(item.end, max(item.start, frame)) - item.start) / 24_000
        guard let word = item.item.speech.words.last(where: { $0.start <= seconds }) else {
            return ReadingSpeechSample(character: Double(segment.textRange.location + (item.item.speech.words.first?.location ?? 0)), word: nil)
        }
        let progress = min(1, max(0, (seconds - word.start) / max(0.01, word.end - word.start)))
        let range = NSRange(location: segment.textRange.location + word.location, length: word.length)
        return ReadingSpeechSample(character: Double(range.location) + Double(word.length) * progress, word: range,
                                   seconds: seconds, sourceOffset: segment.textRange.location, timedWords: item.item.timedWords)
    }
    func saveReadingPlace() { tick(); savePosition(); savePaces() }

    func replayParagraph(previous: Bool = false) {
        guard playing, previewing == nil,
              let start = metrics?.paragraphStart(at: position, previous: previous) else { return }
        seek(chapter: start.chapter, segment: start.segment, autoplay: true)
    }
    func skip(_ delta: Int) {
        var ch = position.chapter; var seg = position.segment + delta
        if seg < 0 && ch > 0 { ch -= 1; seg = max(0, segments(in: ch).count - 1) }
        if seg >= segments(in: ch).count && delta > 0 { ch += 1; seg = 0 }
        guard let book, ch < book.chapters.count else { return }
        seek(chapter: ch, segment: max(0, seg))
    }
    func settingsChanged() {
        let resume = playing; stop(); renderCursor = validPosition(position)
        prepareMetrics()
        fillBuffer(); if resume { play() }
    }
    func setSpeed(_ value: Float) {
        countListening(through: audio.sampleTime)
        guard let id = bookID else { return }
        let rate = min(5, max(0.5, (value * 10).rounded() / 10))
        store?.update(id) { $0.speed = rate }
        audio.rate = rate
        if clock != nil { startClock() }
        refreshReadingEstimate(); fillBuffer(); updateNowPlaying()
    }
    private func prepareMetrics() {
        guard let book else { return }
        if metricsBookID != book.id || metricsVoice != book.voiceID {
            metrics = ReadingMetrics(book: book)
            metricsBookID = book.id; metricsVoice = book.voiceID
            calibrationWords = 0; calibrationSeconds = 0
        }
        refreshReadingEstimate()
    }
    private var elapsedSourceSeconds: Double {
        guard let current = scheduled.first(where: { $0.item.position == position }) else { return pendingSourceOffset }
        return current.item.speech.sourceOffset + min(current.item.speech.duration, Double(max(0, lastSample - current.start)) / 24_000)
    }
    private func refreshReadingEstimate() {
        // Estimates are only visible when paused. Keep the hidden SwiftUI
        // controls from invalidating the chapter once per playback second.
        guard !playing, let metrics, let book else { return }
        let value: ListeningEstimate
        if let snapshot = paceSnapshots[snapshotKey] {
            let words = metrics.remainingWordCount(at: position, elapsedSourceSeconds: elapsedSourceSeconds, secondsPerWord: 60 / max(1, snapshot.sourceWordsPerMinute))
            value = snapshot.estimate(remainingWords: words, speed: speed, finished: book.finished)
        } else {
            let provisional = metrics.estimate(at: position, elapsedSourceSeconds: elapsedSourceSeconds, speed: speed, pace: voicePaces[book.voiceID] ?? VoicePace(), finished: book.finished)
            value = ListeningEstimate(wordsPerMinute: provisional.wordsPerMinute, remainingSeconds: provisional.remainingSeconds, measured: false)
        }
        // Refresh on pause and on changes to the displayed pace/settings.
        let rounded = ListeningEstimate(wordsPerMinute: value.wordsPerMinute, remainingSeconds: ceil(value.remainingSeconds), measured: value.measured)
        if readingEstimate != rounded { readingEstimate = rounded }
    }
    private func recordDuration(_ speech: RenderedSpeech, at position: ReadingPosition, voice: String) {
        #if DEBUG
        if PlaybackSmoke.enabled { return }
        #endif
        guard metricsVoice == voice, metrics?.record(position, seconds: speech.duration) == true else { return }
        var pace = voicePaces[voice] ?? VoicePace()
        pace.record(words: metrics?.wordCount(at: position) ?? 0, audioSeconds: speech.duration)
        voicePaces[voice] = pace
        if paceSnapshots[snapshotKey] == nil {
            calibrationWords += metrics?.wordCount(at: position) ?? 0
            calibrationSeconds += speech.duration
            if calibrationWords >= 40 || successor(position) == nil {
                paceSnapshots[snapshotKey] = BookPaceSnapshot(voice: voice, words: calibrationWords, sourceSeconds: calibrationSeconds)
                if let data = try? JSONEncoder().encode(paceSnapshots) { UserDefaults.standard.set(data, forKey: "bookPaceSnapshots") }
            }
        }
        pacesChanged = true
        refreshReadingEstimate()
    }
    private func savePaces() {
        guard pacesChanged, let data = try? JSONEncoder().encode(voicePaces) else { return }
        pacesChanged = false
        UserDefaults.standard.set(data, forKey: "measuredVoicePaces")
    }
    private var remainingSourceSeconds: Double {
        let scheduledFrames = max(0, nextFrame - lastSample)
        return Double(scheduledFrames) / 24_000 + prepared.reduce(0) { $0 + $1.speech.duration }
    }
    private func fillBuffer() {
        guard producer == nil, previewing == nil, !suspended, renderCursor != nil, let voice = book?.voiceID else { return }
        // Preparing several sentences in a row takes less energy than one at a
        // time, so let the reserve run down by half first.
        guard !nodeStarted || !playing || remainingSourceSeconds < playingReserve / 2 else { return }
        let token = session
        producer = Task {
            defer { if session == token { producer = nil; refreshBufferCount(); savePaces() } }
            do {
                while let cursor = renderCursor, session == token, !Task.isCancelled {
                    // While paused, keep only what Play needs to begin at once.
                    let target = playing ? playingReserve : startingSeconds
                    let ready = prepared.count + scheduled.count
                    if ready >= 48 || remainingSourceSeconds >= target && (playing || ready >= Self.startingSentences) { break }
                    let all = segments(in: cursor.chapter)
                    guard all.indices.contains(cursor.segment) else { renderCursor = successor(cursor); continue }
                    let segment = all[cursor.segment]
                    let full = try await worker.render(text: segment.text, voice: voice, waiting: playing && !nodeStarted)
                    guard session == token, !Task.isCancelled else { return }
                    recordDuration(full, at: cursor, voice: voice)
                    var speech = full
                    if cursor == position {
                        if let character = pendingStartCharacter {
                            if let word = full.words.first(where: { NSLocationInRange(character, $0.range) || $0.location >= character }) {
                                speech = full.excerpt(from: max(0, word.start - 0.008), firstCharacter: word.location)
                            } else {
                                // If alignment is unavailable, speak the exact
                                // text suffix rather than guessing an audio cut.
                                let suffix = (segment.text as NSString).substring(from: character)
                                let tail = try await worker.render(text: suffix, voice: voice, waiting: playing)
                                guard session == token, !Task.isCancelled else { return }
                                let offset = full.duration * Double(character) / Double(max(1, (segment.text as NSString).length))
                                speech = RenderedSpeech(buffer: tail.buffer, words: tail.words.map { WordTiming(location: $0.location + character, length: $0.length, start: $0.start, end: $0.end) }, sourceOffset: offset)
                            }
                        } else if pendingSourceOffset > 0 {
                            speech = full.excerpt(from: pendingSourceOffset)
                        }
                        pendingStartCharacter = nil; pendingSourceOffset = speech.sourceOffset
                    }
                    prepared.append(Prepared(position: cursor, segment: segment, speech: speech))
                    // Resolve a saved intra-sentence place once its alignment
                    // is ready, including before the first Play after launch.
                    if cursor == position, activeCharacterPosition == nil {
                        activeCharacterPosition = Double(segment.textRange.location + (speech.words.first?.location ?? 0))
                        if !playing { objectWillChange.send() }
                    }
                    renderCursor = successor(cursor)
                    if nodeStarted { schedulePrepared() }
                    else { tryBeginPlayback() }
                    refreshBufferCount()
                }
            } catch is CancellationError {} catch {
                guard session == token else { return }; fail(error)
            }
        }
    }
    private var playingReserve: Double { min(180, 45 * Double(speed)) }
    private static let startingSentences = 3
    private var startingSeconds: Double { min(30, 6 * Double(speed)) }
    private func tryBeginPlayback() {
        guard playing, !nodeStarted, !prepared.isEmpty else { return }
        let seconds = prepared.reduce(0) { $0 + $1.speech.duration }
        // A multi-sentence reserve absorbs inference variability. Short books
        // and the end of a chapter/book can start with everything available.
        guard renderCursor == nil || prepared.count >= 48 || (prepared.count >= Self.startingSentences && seconds >= startingSeconds) else { return }
        nodeStarted = true
        schedulePrepared()
        do { try audio.play(); generating = false; startClock(); updateNowPlaying() }
        catch { fail(error) }
    }
    private func schedulePrepared() {
        let token = session
        for item in prepared {
            let value = Scheduled(item: item, start: nextFrame)
            scheduled.append(value); nextFrame = value.end
            audio.schedule(item.speech.buffer, at: value.start) { [weak self] in
                Task { @MainActor in self?.completed(value.end, session: token) }
            }
        }
        prepared.removeAll()
    }
    private func completed(_ end: Int64, session token: UUID) {
        guard token == session, previewing == nil else { return }
        countListening(through: end)
        let finished = scheduled.last { $0.end <= end }?.item
        scheduled.removeAll { $0.end <= end }
        lastSample = max(lastSample, end)
        if scheduled.isEmpty, let finished, let word = finished.speech.words.last {
            // Nothing follows yet. Leave the page at the last spoken word.
            activeCharacterPosition = Double(finished.segment.textRange.location + word.location)
        }
        if let first = scheduled.first {
            changePosition(first.item.position)
        } else if renderCursor == nil && prepared.isEmpty {
            flushListening()
            playing = false; generating = false; audio.stop(); nodeStarted = false; stopClock(); activeWordRange = nil
            if let id = bookID { store?.update(id) { $0.finished = true } }
            savePosition(); updateNowPlaying()
        } else {
            // Rebase after a true underrun; never schedule into an elapsed clock.
            audio.stop(); nodeStarted = false; nextFrame = 0; lastSample = 0; countedFrame = 0
            generating = playing; activeWordRange = nil
            tryBeginPlayback()
        }
        refreshBufferCount(); fillBuffer()
        refreshReadingEstimate()
    }
    private func changePosition(_ value: ReadingPosition) {
        guard position != value else { return }
        let paragraph = activeBlockID, chapter = position.chapter
        // The page being narrated shows paragraphs and a moving line. Rebuild
        // it for the next paragraph, not for every sentence.
        if playing, value.chapter == chapter, segments.indices.contains(value.segment), segments[value.segment].blockID == paragraph { place = value }
        else { position = value }
        activeWordRange = nil; activeCharacterPosition = nil; pendingSourceOffset = 0; savePosition(narrating: playing); updateNowPlaying()
        refreshReadingEstimate()
    }
    /// The page follows the audio on its display link, so this clock only has
    /// to notice when the next sentence begins.
    private func startClock() {
        stopClock(); tick()
        let current = scheduled.first { lastSample < $0.end }
        let left = current.map { Double($0.end - lastSample) / 24_000 / Double(max(0.5, speed)) } ?? 1
        let timer = Timer(timeInterval: min(5, max(0.03, left)), repeats: false) { [weak self] _ in
            Task { @MainActor in guard let self, self.playing, self.nodeStarted else { return }; self.startClock() }
        }
        RunLoop.main.add(timer, forMode: .common); clock = timer
    }
    private func stopClock() { clock?.invalidate(); clock = nil }
    private func tick() {
        guard playing, nodeStarted else { return }
        countListening(through: audio.sampleTime)
        lastSample = max(lastSample, audio.sampleTime)
        if let item = scheduled.first(where: { lastSample >= $0.start && lastSample < $0.end }) {
            changePosition(item.item.position)
            let seconds = Double(lastSample - item.start) / 24_000
            let word = item.item.speech.words.last { $0.start <= seconds }
            let range = word.map { NSRange(location: item.item.segment.textRange.location + $0.location, length: $0.length) }
            if activeWordRange != range {
                activeWordRange = range
                activeCharacterPosition = range.map { Double($0.location) }
            }
        }
        refreshBufferCount()
    }
    private func countListening(through frame: Int64) {
        guard playing, nodeStarted, !generating else { return }
        let end = min(nextFrame, max(countedFrame, frame))
        pendingListeningSeconds += Double(end - countedFrame) / 24_000 / Double(max(0.5, speed))
        countedFrame = end
        if pendingListeningSeconds >= 10 { flushListening() }
    }
    func flushListening() {
        guard pendingListeningSeconds > 0 else { return }
        store?.addListeningTime(pendingListeningSeconds)
        pendingListeningSeconds = 0
    }
    private func refreshBufferCount() {
        let seconds = max(0, (remainingSourceSeconds / Double(max(0.5, speed))).rounded(.down))
        if bufferedSeconds != seconds { bufferedSeconds = seconds }
    }
    private func fail(_ value: Error) {
        self.error = "Speech couldn’t be prepared: \(value.localizedDescription)"
        stop()
    }
    private func savePosition(narrating: Bool = false) {
        guard let id = bookID, previewing == nil else { return }
        store?.savePlace(SavedReadingPlace(bookID: id, position: position, resumeSourceSeconds: elapsedSourceSeconds), narrating: narrating)
    }
    private func updateNowPlaying() {
        #if os(iOS)
        guard let book, !suspended else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: book.title,
            MPMediaItemPropertyArtist: book.author,
            MPMediaItemPropertyAlbumTitle: chapter?.title ?? "",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
            MPMediaItemPropertyPlaybackDuration: scheduled.first?.item.speech.duration ?? 0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(max(0, lastSample - (scheduled.first?.start ?? 0))) / 24_000
        ]
        #endif
    }
    func preview(_ voice: Voice) {
        stop(); previewing = voice.id; let token = session; generating = true
        previewTask = Task { [self] in
            do {
                try activateAudio()
                let speech = try await worker.render(text: "Some books ask to be read. Others ask to be heard. Find a voice that feels like home.", voice: voice.id, waiting: true)
                guard session == token, !Task.isCancelled else { return }
                audio.rate = 1
                audio.schedule(speech.buffer, at: 0) { [weak self] in
                    Task { @MainActor in guard let self, self.session == token else { return }; self.stop() }
                }
                try audio.play(); generating = false
            } catch { guard session == token, !Task.isCancelled else { return }; fail(error) }
        }
    }
    func updateAmbience() {
        ambienceTask?.cancel()
        guard let store else { return }
        let scene = store.soundscape
        let volume = Float(store.soundscapeVolume)
        guard scene != .off else { audio.configureAmbience(nil, volume: volume); if ambiencePreviewing { ambiencePreviewing = false; audio.pause() }; return }
        ambienceTask = Task {
            let values = await Task.detached(priority: .utility) { SoundscapeSynthesizer.samples(for: scene) }.value
            guard !Task.isCancelled, self.store?.soundscape == scene else { return }
            let buffer = AVAudioPCMBuffer(pcmFormat: NarrationAudio.format, frameCapacity: AVAudioFrameCount(values.count))!
            buffer.frameLength = buffer.frameCapacity
            values.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
            audio.configureAmbience(buffer, volume: Float(self.store?.soundscapeVolume ?? 0.25))
            if ambiencePreviewing { try? audio.previewAmbience() }
        }
    }
    func setAmbienceVolume(_ value: Double) { store?.soundscapeVolume = value; audio.setAmbienceVolume(Float(value)) }
    func toggleAmbiencePreview() {
        guard !playing else { return }
        if ambiencePreviewing { ambiencePreviewing = false; audio.pause(); ambiencePreviewTask?.cancel(); return }
        do { try activateAudio(); ambiencePreviewing = true; try audio.previewAmbience() }
        catch { self.error = error.localizedDescription; ambiencePreviewing = false }
        ambiencePreviewTask = Task {
            do { try await Task.sleep(nanoseconds: 12_000_000_000); if !playing { ambiencePreviewing = false; audio.pause() } } catch {}
        }
    }
    func setSleep(minutes: Int?) {
        scheduleSleep(after: minutes.map { Double($0) * 60 })
    }
    func scheduleSleep(after seconds: TimeInterval?) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepUntil = nil
        guard let seconds, seconds.isFinite, seconds > 0 else { return }
        sleepUntil = Date().addingTimeInterval(seconds)
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.sleepTask = nil
            self.sleepUntil = nil
            // A regular pause preloads more sentences. At bedtime let the
            // audio graph, the producer and Core ML rest until the next Play.
            self.stop(preservingPlace: true)
            self.store?.flush()
            await self.worker.releaseModels()
        }
    }
    func refreshCache() { Task { cacheBytes = await worker.cacheBytes() } }
    func clearCache() {
        Task {
            do { try await worker.clear(); refreshCache(); fillBuffer() }
            catch { self.error = error.localizedDescription }
        }
    }
}
