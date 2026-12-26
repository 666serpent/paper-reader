import SwiftUI
import ReaderCore

actor LibraryWriter {
    func save(_ books: [Book], to repository: LibraryRepository) throws { try repository.save(books) }
    func save(_ place: SavedReadingPlace, to repository: LibraryRepository) throws { try repository.save(place) }
}

@MainActor final class ReaderStore: ObservableObject {
    @Published var books: [Book] = []
    @Published var error: String?
    @Published var importing = false
    @Published var onlineSources: [OnlineSource] = {
        guard let data = UserDefaults.standard.data(forKey: "onlineLibrarySources") else { return [OnlineSource.annasArchive] }
        return (try? JSONDecoder().decode([OnlineSource].self, from: data)) ?? [OnlineSource.annasArchive]
    }() { didSet { if let data = try? JSONEncoder().encode(onlineSources) { UserDefaults.standard.set(data, forKey: "onlineLibrarySources") } } }
    @Published var soundscape = Soundscape(rawValue: UserDefaults.standard.string(forKey: "soundscape") ?? "") ?? .off {
        didSet { UserDefaults.standard.set(soundscape.rawValue, forKey: "soundscape") }
    }
    @Published var soundscapeVolume = UserDefaults.standard.object(forKey: "soundscapeVolume") as? Double ?? 0.25 {
        didSet { UserDefaults.standard.set(soundscapeVolume, forKey: "soundscapeVolume") }
    }
    @Published var topTapAction = ReaderTapAction(rawValue: UserDefaults.standard.string(forKey: "topReadingTap") ?? "") ?? .replayParagraph {
        didSet { UserDefaults.standard.set(topTapAction.rawValue, forKey: "topReadingTap") }
    }
    @Published var bottomTapAction = ReaderTapAction(rawValue: UserDefaults.standard.string(forKey: "bottomReadingTap") ?? "") ?? .pauseResume {
        didSet { UserDefaults.standard.set(bottomTapAction.rawValue, forKey: "bottomReadingTap") }
    }
    @Published var selectedBook: UUID?
    @Published var readingRefreshRate = ReadingRefreshRate(rawValue: UserDefaults.standard.integer(forKey: "readingRefreshRate")) ?? .standard {
        didSet {
            #if DEBUG
            if PlaybackSmoke.enabled { return }
            #endif
            UserDefaults.standard.set(readingRefreshRate.rawValue, forKey: "readingRefreshRate")
        }
    }
    @Published var appearance: ReaderAppearance = {
        if let data = UserDefaults.standard.data(forKey: "readerAppearance"), var value = try? JSONDecoder().decode(ReaderAppearance.self, from: data) {
            if !UserDefaults.standard.bool(forKey: "compactParagraphSpacingV1") {
                if value.paragraphSpacing == 18 { value.paragraphSpacing = 8 }
                if let migrated = try? JSONEncoder().encode(value.validated()) { UserDefaults.standard.set(migrated, forKey: "readerAppearance") }
                UserDefaults.standard.set(true, forKey: "compactParagraphSpacingV1")
            }
            return value.validated()
        }
        var value = ReaderAppearance()
        if let size = UserDefaults.standard.object(forKey: "readerFontSize") as? Double { value.fontSize = size }
        value.themeID = UserDefaults.standard.string(forKey: "readerTheme") ?? "System"
        return value.validated()
    }() { didSet { if let data = try? JSONEncoder().encode(appearance) { UserDefaults.standard.set(data, forKey: "readerAppearance") } } }
    @Published var customThemes: [ReaderTheme] = {
        guard let data = UserDefaults.standard.data(forKey: "customReaderThemes") else { return [] }
        return (try? JSONDecoder().decode([ReaderTheme].self, from: data)) ?? []
    }() { didSet { if let data = try? JSONEncoder().encode(customThemes) { UserDefaults.standard.set(data, forKey: "customReaderThemes") } } }
    @Published var importedFonts: [String] = []
    // Counted every few seconds of narration, when nothing on screen shows it.
    private(set) var listeningSeconds = UserDefaults.standard.double(forKey: "totalListeningSeconds")
    var fontSize: Double { get { appearance.fontSize } set { appearance.fontSize = newValue } }
    var serif: Bool { get { appearance.fontName == "System Serif" } set { appearance.fontName = newValue ? "System Serif" : "System Sans" } }
    var theme: String { get { appearance.themeID } set { appearance.themeID = newValue } }
    private var chosenTheme: ReaderTheme? { (ReaderTheme.builtins + customThemes).first { $0.id == theme } }
    var selectedTheme: ReaderTheme? { ultraSaver ? .ultraSaver : chosenTheme }
    var pageBackground: Color {
        if let value = selectedTheme { return Color(readerHex: value.background) }
        #if os(iOS)
        return Color(uiColor: .systemBackground)
        #else
        return Color(nsColor: .textBackgroundColor)
        #endif
    }
    var pageText: Color { selectedTheme.map { Color(readerHex: $0.text) } ?? .primary }
    @AppStorage("defaultVoice") var defaultVoice = "af_bella"
    @Published var keepAwake = UserDefaults.standard.bool(forKey: "keepAwake") {
        didSet {
            #if DEBUG
            if PlaybackSmoke.enabled { return }
            #endif
            UserDefaults.standard.set(keepAwake, forKey: "keepAwake")
        }
    }
    /// Off by default: narration follows the page and pauses with the screen.
    @Published var backgroundListening = UserDefaults.standard.bool(forKey: "backgroundListening") {
        didSet {
            #if DEBUG
            if PlaybackSmoke.enabled { return }
            #endif
            UserDefaults.standard.set(backgroundListening, forKey: "backgroundListening")
        }
    }
    /// The page stands still and turns by itself, dim on black.
    @Published var ultraSaver = UserDefaults.standard.bool(forKey: "ultraSaver") {
        didSet {
            #if DEBUG
            if PlaybackSmoke.enabled { return }
            #endif
            UserDefaults.standard.set(ultraSaver, forKey: "ultraSaver")
        }
    }
    @AppStorage("favoriteVoices") var favoriteVoices = "af_bella,af_heart"
    @Published var highlightHex = UserDefaults.standard.string(forKey: "spokenWordColor") ?? "B8B8B8" {
        didSet { UserDefaults.standard.set(highlightHex, forKey: "spokenWordColor") }
    }
    @Published var highlightWords = UserDefaults.standard.object(forKey: "highlightSpokenWord") as? Bool ?? true {
        didSet { UserDefaults.standard.set(highlightWords, forKey: "highlightSpokenWord") }
    }
    var highlightColor: Color {
        let value = UInt64(highlightHex, radix: 16) ?? 0xB8B8B8
        return Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
    func setHighlightColor(_ color: Color) {
        #if os(iOS)
        let platform = UIColor(color)
        #else
        let platform = NSColor(color).usingColorSpace(.deviceRGB) ?? .systemGreen
        #endif
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        platform.getRed(&r, green: &g, blue: &b, alpha: &a)
        highlightHex = String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
    let repository: LibraryRepository
    let usage: UsageLog
    private let writer = LibraryWriter()
    private var saveTask: Task<Void, Never>?
    private var livePlace: SavedReadingPlace?
    private var placeTask: Task<Void, Never>?
    // Never replace a library that is still on disk but could not be read.
    private var canSave = true

    init(libraryDirectory: URL? = nil) {
        importedFonts = ReaderFonts.shared.load()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var location = ProcessInfo.processInfo.environment["STILL_DATA_DIRECTORY"].map { URL(fileURLWithPath: $0) } ?? support.appendingPathComponent("StillReader/Library")
        var logUsage = libraryDirectory == nil && ProcessInfo.processInfo.environment["STILL_DATA_DIRECTORY"] == nil
        #if DEBUG
        if PlaybackSmoke.enabled {
            location = support.appendingPathComponent("StillReader/PlaybackSmoke")
            logUsage = false
        }
        #endif
        usage = UsageLog(file: logUsage ? support.appendingPathComponent("StillReader/Usage/usage-v1.json") : nil)
        repository = try! LibraryRepository(directory: libraryDirectory ?? location)
        defaultVoice = Voice.available(defaultVoice)
        var loaded = true
        do { books = try repository.load() } catch {
            loaded = false; canSave = repository.isEmpty
            self.error = "Your library couldn’t be loaded: \(error.localizedDescription)" + (canSave ? " The original file was kept in Paper’s data." : "")
        }
        if loaded && books.isEmpty && !UserDefaults.standard.bool(forKey: "installedWelcome") {
            books = [Self.welcome]
            do { try repository.save(books); UserDefaults.standard.set(true, forKey: "installedWelcome") } catch { self.error = error.localizedDescription }
        }
    }
    var colorScheme: ColorScheme? { selectedTheme.map { $0.dark ? .dark : .light } }
    func selectTheme(_ id: String) {
        theme = id
        if let chosenTheme { highlightHex = chosenTheme.highlight }
    }
    func addListeningTime(_ seconds: Double) {
        guard seconds.isFinite, seconds > 0 else { return }
        listeningSeconds += seconds
        #if DEBUG
        if PlaybackSmoke.enabled { return }
        #endif
        UserDefaults.standard.set(listeningSeconds, forKey: "totalListeningSeconds")
        usage.checkpointIfNeeded()
    }
    func importFont(_ url: URL) {
        do { let names = try ReaderFonts.shared.add(url); importedFonts = ReaderFonts.shared.load(); if let name = names.first { appearance.fontName = name } }
        catch { self.error = error.localizedDescription }
    }
    func editMetadata(_ id: UUID, title: String, author: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        update(id) { $0.title = clean; $0.author = author.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    func book(_ id: UUID) -> Book? { books.first { $0.id == id } }
    func update(_ id: UUID, _ change: (inout Book) -> Void) {
        guard let index = books.firstIndex(where: { $0.id == id }) else { return }
        change(&books[index]); persist()
    }
    /// While narration runs, only a small file records the place. The library,
    /// with the text of every book, is saved when listening pauses.
    func savePlace(_ place: SavedReadingPlace, narrating: Bool) {
        livePlace = place
        guard narrating else { mergePlace(); persist(); return }
        guard placeTask == nil, canSave else { return }
        placeTask = Task {
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            placeTask = nil
            if let livePlace { try? await writer.save(livePlace, to: repository) }
        }
    }
    private func mergePlace() {
        placeTask?.cancel(); placeTask = nil
        guard let place = livePlace else { return }
        livePlace = nil
        guard let index = books.firstIndex(where: { $0.id == place.bookID }) else { return }
        books[index].position = place.position; books[index].resumeSourceSeconds = place.resumeSourceSeconds
    }
    func persist() {
        saveTask?.cancel()
        guard canSave else { return }
        mergePlace()
        let snapshot = books
        saveTask = Task {
            do {
                try await Task.sleep(nanoseconds: 350_000_000)
                try Task.checkCancellation()
                try await writer.save(snapshot, to: repository)
            } catch is CancellationError {} catch { self.error = "Couldn’t save your library: \(error.localizedDescription)" }
        }
    }
    func flush() {
        saveTask?.cancel()
        guard canSave else { return }
        mergePlace()
        do { try repository.save(books) } catch { self.error = error.localizedDescription }
    }
    func open(_ id: UUID) {
        update(id) { $0.lastOpened = Date() }; selectedBook = id
    }
    func addText(title: String, text: String) {
        do {
            var book = try BookImporter.fromText(text, title: title); book.voiceID = defaultVoice
            books.insert(book, at: 0); persist(); open(book.id)
        } catch { self.error = error.localizedDescription }
    }
    func importFile(_ url: URL) async {
        importing = true; defer { importing = false }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let repo = repository
            var book = try await Task.detached(priority: .userInitiated) { try BookImporter.read(url, repository: repo) }.value
            book.voiceID = defaultVoice; books.insert(book, at: 0); persist(); open(book.id)
        } catch { self.error = error.localizedDescription }
    }
    func delete(_ id: UUID) {
        guard canSave else { return }
        mergePlace()
        let previous = books
        books.removeAll { $0.id == id }
        do { saveTask?.cancel(); try repository.save(books); try repository.removeAssets(id) }
        catch { books = previous; self.error = error.localizedDescription }
    }
    func asset(_ book: Book, _ asset: String) -> URL? { repository.assetURL(bookID: book.id, asset: asset) }
    func toggleFavorite(_ id: String) {
        var ids = Set(favoriteVoices.split(separator: ",").map(String.init))
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        favoriteVoices = ids.sorted().joined(separator: ",")
    }
    static var welcome: Book {
        Book(title: "A quieter kind of reading", author: "Welcome to Paper", chapters: [
            Chapter(title: "Make yourself at home", blocks: [
                ReadingBlock(kind: .heading, text: "A quieter kind of reading"),
                ReadingBlock(text: "Some books ask to be read. Others ask to be heard. Paper gives you room for both."),
                ReadingBlock(text: "Tap play to hear Bella, one of the Kokoro voices included with your library. Every sentence is generated here on your device. Your books stay with you, even in airplane mode."),
                ReadingBlock(text: "Tap the page while listening to pause. Play resumes your saved place, or tap a word while paused to start reading there. Swipe right from the left half to replay the current paragraph; two quick swipes go to the previous one. You can change the pace or choose another voice. Lock the screen or leave Paper and the story pauses, or turn on background listening in Settings to keep going. Your place will be waiting when you return."),
                ReadingBlock(text: "Add an EPUB, PDF, or text file from the plus button in your library. You can also paste your own text. Illustrations in EPUB books stay alongside their paragraphs."),
                ReadingBlock(text: "There is no account to create and no subscription to unlock. Just a book, a voice, and a little time.")
            ]),
            Chapter(title: "Your next chapter", blocks: [ReadingBlock(kind: .heading, text: "Your next chapter"), ReadingBlock(text: "This is your personal reader. Start with a favorite book, then shape the details around the way you like to read. Happy listening.")])
        ])
    }
}
