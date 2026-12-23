import Foundation

/// The place in the book being read. Saved during narration instead of the
/// whole library, which holds the full text of every book.
public struct SavedReadingPlace: Codable, Equatable, Sendable {
    public var bookID: UUID
    public var position: ReadingPosition
    public var resumeSourceSeconds: Double?
    public var date = Date()
    public init(bookID: UUID, position: ReadingPosition, resumeSourceSeconds: Double?) {
        self.bookID = bookID; self.position = position; self.resumeSourceSeconds = resumeSourceSeconds
    }
}

public struct LibraryRepository: Sendable {
    public let directory: URL
    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    private var library: URL { directory.appendingPathComponent("library.json") }
    private var place: URL { directory.appendingPathComponent("reading-place.json") }
    /// False while a library exists that could not be read, so nothing replaces it.
    public var isEmpty: Bool { !FileManager.default.fileExists(atPath: library.path) }
    public func load() throws -> [Book] {
        guard !isEmpty else { return [] }
        let data = try Data(contentsOf: library)
        var books: [Book]
        do { books = try JSONDecoder().decode([Book].self, from: data) } catch {
            // Set a damaged file aside for recovery before anything new is saved.
            let kept = directory.appendingPathComponent("library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: library, to: kept)
            throw error
        }
        // Every save of the library includes the place known at that time.
        let saved = try library.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
        if let place = try? JSONDecoder().decode(SavedReadingPlace.self, from: Data(contentsOf: place)), place.date > saved,
           let index = books.firstIndex(where: { $0.id == place.bookID }) {
            books[index].position = place.position; books[index].resumeSourceSeconds = place.resumeSourceSeconds
        }
        // Books may still name a voice that is no longer included. Its timing
        // does not fit another voice, so restart the current sentence.
        for index in books.indices where Voice.available(books[index].voiceID) != books[index].voiceID {
            books[index].voiceID = Voice.standard; books[index].resumeSourceSeconds = nil
        }
        return books
    }
    /// The books must already contain the latest reading place.
    public func save(_ books: [Book]) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(books).write(to: library, options: .atomic)
        try? FileManager.default.removeItem(at: place)
    }
    public func save(_ value: SavedReadingPlace) throws {
        try JSONEncoder().encode(value).write(to: place, options: .atomic)
    }
    public func bookDirectory(_ id: UUID) throws -> URL {
        let url = directory.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    public func assetURL(bookID: UUID, asset: String) -> URL? {
        let base = directory.appendingPathComponent(bookID.uuidString).standardizedFileURL
        let url = base.appendingPathComponent(asset).standardizedFileURL
        guard url.path.hasPrefix(base.path + "/") else { return nil }
        return url
    }
    public func removeAssets(_ id: UUID) throws {
        let url = directory.appendingPathComponent(id.uuidString)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
