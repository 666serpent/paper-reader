import Foundation

public struct LibraryRepository: Sendable {
    public let directory: URL
    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    public func load() throws -> [Book] {
        let url = directory.appendingPathComponent("library.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([Book].self, from: Data(contentsOf: url))
    }
    public func save(_ books: [Book]) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(books).write(to: directory.appendingPathComponent("library.json"), options: .atomic)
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
