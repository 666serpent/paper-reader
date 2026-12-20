import Foundation
import AVFoundation

/// A disposable disk cache. Call from the speech worker's serial actor; queued
/// audio owns its PCM in memory and never depends on files retained here.
public struct SpeechAudioCache: Sendable {
    public struct Entry: Sendable {
        public let audio: URL
        public let metadata: URL
    }
    public let directory: URL
    public let maximumBytes: Int64
    public let targetBytes: Int64
    private let minimumFreeBytes: Int64
    private let availableCapacity: @Sendable () -> Int64?
    public init(directory: URL, maximumBytes: Int64 = 256 * 1_024 * 1_024,
                targetBytes: Int64 = 192 * 1_024 * 1_024, minimumFreeBytes: Int64 = 256 * 1_024 * 1_024,
                availableCapacity: (@Sendable () -> Int64?)? = nil) {
        self.directory = directory
        self.maximumBytes = max(0, maximumBytes)
        self.targetBytes = min(max(0, targetBytes), max(0, maximumBytes))
        self.minimumFreeBytes = max(0, minimumFreeBytes)
        self.availableCapacity = availableCapacity ?? {
            (try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        }
    }
    public func entry(for key: String) -> Entry? {
        guard valid(key) else { return nil }
        let value = paths(key)
        guard FileManager.default.fileExists(atPath: value.audio.path), FileManager.default.fileExists(atPath: value.metadata.path) else {
            remove(key); return nil
        }
        return value
    }
    public func touch(_ key: String, at date: Date = Date()) {
        guard valid(key) else { return }
        let entry = paths(key)
        for file in [entry.audio, entry.metadata] { try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path) }
    }
    public func remove(_ key: String) {
        guard valid(key) else { return }
        let entry = paths(key)
        for file in [entry.audio, entry.metadata] { try? FileManager.default.removeItem(at: file) }
    }
    /// Cache failures never fail narration. Close the WAV before publishing it;
    /// metadata is the commit marker for a complete audio/timing pair.
    @discardableResult public func store(_ buffer: AVAudioPCMBuffer, metadata: Data, for key: String) -> Bool {
        let estimatedBytes = Int64(buffer.frameLength) * Int64(buffer.format.streamDescription.pointee.mBytesPerFrame) + Int64(metadata.count) + 4_096
        guard valid(key), estimatedBytes <= maximumBytes else { return false }
        let temporary = directory.appendingPathComponent(".partial-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            trim()
            try write(buffer, to: temporary)
            remove(key)
            let entry = paths(key)
            try FileManager.default.moveItem(at: temporary, to: entry.audio)
            try metadata.write(to: entry.metadata, options: .atomic)
            touch(key)
            trim(protecting: [key])
            return true
        } catch { remove(key); return false }
    }
    private func write(_ buffer: AVAudioPCMBuffer, to url: URL) throws {
        let file = try AVAudioFile(forWriting: url, settings: buffer.format.settings)
        try file.write(from: buffer)
    }
    /// Evict least recently used complete entries to a low-water mark, not one
    /// file at a time. Also repair incomplete writes and clear abandoned temps.
    @discardableResult public func trim(protecting keys: Set<String> = []) -> Int64 {
        let entries = inventory(repair: true)
        var total = entries.reduce(Int64(0)) { $0 + $1.bytes }
        let shortage = max(0, minimumFreeBytes - (availableCapacity() ?? Int64.max))
        guard total > maximumBytes || shortage > 0 else { return total }
        let target = min(targetBytes, max(0, total - shortage))
        for entry in entries.sorted(by: { $0.used < $1.used }) where total > target && !keys.contains(entry.key) {
            remove(entry.key)
            let value = paths(entry.key)
            // Count only successfully removed bytes, so failed deletions do
            // not pretend the cache is below its budget.
            total -= entry.bytes - size(value.audio) - size(value.metadata)
        }
        return total
    }
    public var byteCount: Int64 { inventory(repair: false).reduce(0) { $0 + $1.bytes } }
    public func clear() throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    private struct StoredEntry {
        let key: String
        let bytes: Int64
        let used: Date
    }
    private func inventory(repair: Bool) -> [StoredEntry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        let names = Set(files.map(\.lastPathComponent))
        var result: [StoredEntry] = []
        for file in files {
            if file.lastPathComponent.hasPrefix(".partial-") {
                if repair { try? FileManager.default.removeItem(at: file) }
                continue
            }
            let key = file.deletingPathExtension().lastPathComponent
            guard valid(key), ["wav", "json"].contains(file.pathExtension) else { continue }
            guard names.contains(key + ".wav"), names.contains(key + ".json") else {
                if repair { remove(key) }; continue
            }
            guard file.pathExtension == "wav" else { continue }
            let entry = paths(key)
            let date = (try? entry.metadata.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            result.append(StoredEntry(key: key, bytes: size(entry.audio) + size(entry.metadata), used: date))
        }
        return result
    }
    private func paths(_ key: String) -> Entry {
        Entry(audio: directory.appendingPathComponent(key + ".wav"), metadata: directory.appendingPathComponent(key + ".json"))
    }
    private func size(_ url: URL) -> Int64 { Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    private func valid(_ key: String) -> Bool {
        !key.isEmpty && key.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
    }
}
