import SwiftUI
import CoreText
import ReaderCore

extension Color {
    init(readerHex: String) {
        let n = UInt64(readerHex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x808080
        self.init(red: Double((n >> 16) & 255) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255)
    }
    var readerHex: String {
        #if os(iOS)
        let platform = UIColor(self)
        #else
        let platform = NSColor(self).usingColorSpace(.deviceRGB) ?? .gray
        #endif
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        platform.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}

@MainActor final class ReaderFonts {
    static let shared = ReaderFonts()
    private var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("StillReader/Fonts")
    }
    func load() -> [String] {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []).flatMap { register($0) }.sorted()
    }
    func add(_ url: URL) throws -> [String] {
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard ["ttf", "otf", "ttc"].contains(url.pathExtension.lowercased()),
              (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 25_000_000 else {
            throw NSError(domain: "Still", code: 10, userInfo: [NSLocalizedDescriptionKey: "Choose a TTF, OTF or TTC font file under 25 MB."])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
        try FileManager.default.copyItem(at: url, to: target)
        let names = register(target)
        if names.isEmpty { try? FileManager.default.removeItem(at: target); throw NSError(domain: "Still", code: 11, userInfo: [NSLocalizedDescriptionKey: "This file does not contain a supported font."]) }
        return names
    }
    private func register(_ url: URL) -> [String] {
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] ?? []
        return descriptors.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
    }
    static let builtins = ["System Serif", "System Sans", "System Rounded", "Georgia", "Palatino-Roman", "Baskerville", "Charter-Roman", "TimesNewRomanPSMT"]
    static func displayName(_ name: String) -> String {
        ["Palatino-Roman": "Palatino", "Charter-Roman": "Charter", "TimesNewRomanPSMT": "Times New Roman"][name] ?? name
    }
}
