import Foundation
import PDFKit
import ZIPFoundation
#if canImport(FoundationXML)
import FoundationXML
#endif
#if os(iOS)
import UIKit
#else
import AppKit
#endif

public enum ImportError: LocalizedError {
    case unsupported, empty, corrupt(String), tooLarge, protected
    public var errorDescription: String? {
        switch self {
        case .unsupported: return "Choose an EPUB, PDF, TXT, Markdown, HTML, RTF, or DOCX file."
        case .empty: return "This file has no readable text. Scanned PDFs need OCR, which isn’t included in this version."
        case .corrupt(let reason): return "The file couldn’t be read. \(reason)"
        case .tooLarge: return "This file exceeds the 200 MB import limit."
        case .protected: return "This book is encrypted or protected by DRM. Please import an unprotected copy."
        }
    }
}

public enum BookImporter {
    public static func fromText(_ text: String, title: String) throws -> Book {
        let blocks = paragraphs(text)
        guard !blocks.isEmpty else { throw ImportError.empty }
        return Book(title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : title,
                    chapters: [Chapter(title: "Text", blocks: blocks)])
    }
    public static func read(_ url: URL, repository: LibraryRepository) throws -> Book {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 200_000_000 else { throw ImportError.tooLarge }
        let title = url.deletingPathExtension().lastPathComponent
        switch url.pathExtension.lowercased() {
        case "epub": return try epub(url, repository: repository)
        case "pdf":
            guard let pdf = PDFDocument(url: url) else { throw ImportError.corrupt("Invalid PDF.") }
            guard !pdf.isLocked else { throw ImportError.protected }
            let chapters = (0..<pdf.pageCount).compactMap { index -> Chapter? in
                let blocks = paragraphs(pdf.page(at: index)?.string ?? "")
                return blocks.isEmpty ? nil : Chapter(title: "Page \(index + 1)", blocks: blocks)
            }
            guard !chapters.isEmpty else { throw ImportError.empty }
            return Book(title: (pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String) ?? title,
                        author: (pdf.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String) ?? "PDF document", chapters: chapters)
        case "txt", "md", "markdown": return try fromText(decode(try Data(contentsOf: url)), title: title)
        case "html", "htm", "xhtml":
            let document = Markup.read(try Data(contentsOf: url))
            guard document.blocks.contains(where: { !$0.text.isEmpty }) else { throw ImportError.empty }
            return Book(title: document.title.isEmpty ? title : document.title, chapters: [Chapter(title: title, blocks: document.blocks.filter { $0.kind != .image })])
        case "rtf":
            let data = try Data(contentsOf: url)
            let text = try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
            return try fromText(text, title: title)
        case "docx":
            let zip = try SafeArchive(url)
            let markup = Markup.read(try zip.data("word/document.xml"))
            return try fromText(markup.blocks.map(\.text).joined(separator: "\n\n"), title: title)
        default: throw ImportError.unsupported
        }
    }
    static func decode(_ data: Data) -> String {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }
    static func paragraphs(_ text: String) -> [ReadingBlock] {
        text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").compactMap {
            let clean = $0.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? nil : ReadingBlock(text: clean)
        }
    }
    private static func epub(_ url: URL, repository: LibraryRepository) throws -> Book {
        let zip = try SafeArchive(url)
        let container = XMLTree(try zip.data("META-INF/container.xml"))
        guard let opfPath = container.elements.first(where: { $0.name == "rootfile" })?.attributes["full-path"] else { throw ImportError.corrupt("EPUB container has no package.") }
        let opf = XMLTree(try zip.data(opfPath))
        let base = (opfPath as NSString).deletingLastPathComponent
        let items = opf.elements.filter { $0.name == "item" }
        let byID = Dictionary(items.compactMap { element -> (String, XMLElement)? in
            guard let id = element.attributes["id"] else { return nil }; return (id, element)
        }, uniquingKeysWith: { first, _ in first })
        var book = Book(title: opf.elements.first(where: { $0.name == "title" })?.text ?? url.deletingPathExtension().lastPathComponent,
                        author: opf.elements.first(where: { $0.name == "creator" })?.text ?? "Unknown author", chapters: [])
        let folder = try repository.bookDirectory(book.id)
        var imported = false
        defer { if !imported { try? repository.removeAssets(book.id) } }
        var savedAssets: [String: String] = [:]
        func saveAsset(_ path: String) throws -> String {
            if let existing = savedAssets[path] { return existing }
            let ext = (path as NSString).pathExtension.lowercased()
            guard ["jpg", "jpeg", "png", "gif", "webp", "heic"].contains(ext) else { throw ImportError.unsupported }
            let name = UUID().uuidString + "." + ext
            try zip.data(path).write(to: folder.appendingPathComponent(name), options: .atomic)
            savedAssets[path] = name; return name
        }
        let coverID = opf.elements.first(where: { $0.name == "meta" && $0.attributes["name"] == "cover" })?.attributes["content"]
        if let cover = items.first(where: { ($0.attributes["properties"] ?? "").contains("cover-image") || $0.attributes["id"] == coverID }), let href = cover.attributes["href"] {
            book.cover = try? saveAsset(SafeArchive.resolve(href, relativeTo: base))
        }
        for ref in opf.elements where ref.name == "itemref" && ref.attributes["linear"] != "no" {
            guard let id = ref.attributes["idref"], let item = byID[id], let href = item.attributes["href"],
                  !(item.attributes["properties"] ?? "").contains("nav") else { continue }
            let path = SafeArchive.resolve(href, relativeTo: base)
            let markup = Markup.read(try zip.data(path))
            var blocks: [ReadingBlock] = []
            for var block in markup.blocks {
                if block.kind == .image, let asset = block.asset {
                    guard let saved = try? saveAsset(SafeArchive.resolve(asset, relativeTo: (path as NSString).deletingLastPathComponent)) else { continue }
                    block.asset = saved
                }
                blocks.append(block)
            }
            // Each spine document remains one chapter, including inline illustrations.
            guard !blocks.isEmpty else { continue }
            let name = blocks.first(where: { $0.kind == .heading })?.text ?? (markup.title.isEmpty ? "Section \(book.chapters.count + 1)" : markup.title)
            book.chapters.append(Chapter(title: name, blocks: blocks))
        }
        guard book.chapters.contains(where: { !SpeechSegment.make(from: $0).isEmpty }) else {
            if zip.has("META-INF/encryption.xml") { throw ImportError.protected }
            throw ImportError.empty
        }
        imported = true; return book
    }
}

private struct SafeArchive {
    let archive: Archive
    init(_ url: URL) throws {
        archive = try Archive(url: url, accessMode: .read)
        var total: UInt64 = 0
        for entry in archive {
            guard entry.uncompressedSize < 32_000_000 else { throw ImportError.tooLarge }
            total += entry.uncompressedSize
            guard total < 200_000_000 else { throw ImportError.tooLarge }
        }
    }
    func has(_ path: String) -> Bool { archive[path] != nil }
    func data(_ path: String) throws -> Data {
        guard !path.hasPrefix("/"), !path.split(separator: "/").contains(".."), let entry = archive[path], entry.type == .file else {
            throw ImportError.corrupt("Missing or unsafe entry: \(path)")
        }
        var data = Data()
        _ = try archive.extract(entry) { chunk in
            guard data.count + chunk.count <= 32_000_000 else { throw ImportError.tooLarge }
            data.append(chunk)
        }
        return data
    }
    static func resolve(_ href: String, relativeTo base: String) -> String {
        let href = String(href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        let decoded = href.removingPercentEncoding ?? href
        return URL(fileURLWithPath: "/" + base).appendingPathComponent(decoded).standardizedFileURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

private struct XMLElement {
    var name: String
    var attributes: [String: String]
    var text = ""
}

private final class XMLTree: NSObject, XMLParserDelegate {
    var elements: [XMLElement] = []
    var stack: [Int] = []
    init(_ data: Data) {
        super.init(); let parser = XMLParser(data: data); parser.delegate = self
        parser.shouldResolveExternalEntities = false; parser.parse()
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        guard stack.count < 64 else { parser.abortParsing(); return }
        elements.append(XMLElement(name: name.components(separatedBy: ":").last ?? name, attributes: attributes)); stack.append(elements.count - 1)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { for index in stack { elements[index].text += string } }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { _ = stack.popLast() }
}

private struct Markup {
    var title: String
    var blocks: [ReadingBlock]
    static func read(_ data: Data) -> Markup {
        // Tokenize markup without loading scripts, remote assets, styles, or external entities.
        let source = BookImporter.decode(data)
        let regex = try! NSRegularExpression(pattern: #"<!--[\s\S]*?-->|<[^>]*>|[^<]+"#)
        var blocks: [ReadingBlock] = []; var buffer = ""; var kind: ReadingBlock.Kind = .paragraph
        var title = ""; var titleMode = false; var ignored: String?
        func clean(_ text: String) -> String {
            let entities = ["&nbsp;":" ", "&amp;":"&", "&lt;":"<", "&gt;":">", "&quot;":"\"", "&apos;":"'", "&mdash;":"—", "&ndash;":"–", "&rsquo;":"’", "&lsquo;":"‘", "&rdquo;":"”", "&ldquo;":"“", "&hellip;":"…"]
            var result = text
            for (key, value) in entities { result = result.replacingOccurrences(of: key, with: value) }
            let numbers = try! NSRegularExpression(pattern: #"&#(x[0-9a-fA-F]+|[0-9]+);"#)
            for match in numbers.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed() {
                let code = (result as NSString).substring(with: match.range(at: 1))
                let number = code.hasPrefix("x") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
                if let number, let scalar = UnicodeScalar(number), let range = Range(match.range, in: result) { result.replaceSubrange(range, with: String(scalar)) }
            }
            return result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func flush() { let text = clean(buffer); if !text.isEmpty { blocks.append(ReadingBlock(kind: kind, text: text)) }; buffer = "" }
        for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            let token = (source as NSString).substring(with: match.range)
            if token.hasPrefix("<") {
                if token.hasPrefix("<!") || token.hasPrefix("<?") { continue }
                let closing = token.hasPrefix("</")
                let body = token.dropFirst(closing ? 2 : 1)
                let name = String(body.prefix { !$0.isWhitespace && $0 != ">" && $0 != "/" }).lowercased().components(separatedBy: ":").last ?? ""
                if let ignore = ignored { if closing && name == ignore { ignored = nil }; continue }
                if ["script", "style", "head"].contains(name), !closing { ignored = name; continue }
                if name == "title" { titleMode = !closing; continue }
                if ["p", "div", "section", "article", "li", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "br", "tr"].contains(name) {
                    flush(); kind = !closing && name.hasPrefix("h") ? .heading : .paragraph
                }
                if name == "img" || name == "image", !closing {
                    flush()
                    let attrs = try! NSRegularExpression(pattern: #"(?:src|href|xlink:href)\s*=\s*["']([^"']+)["']"#, options: .caseInsensitive)
                    if let m = attrs.firstMatch(in: token, range: NSRange(token.startIndex..., in: token)) {
                        blocks.append(ReadingBlock(kind: .image, text: "", asset: (token as NSString).substring(with: m.range(at: 1))))
                    }
                }
            } else if ignored == nil {
                if titleMode { title += clean(token) } else { buffer += token }
            }
        }
        flush(); return Markup(title: title, blocks: blocks)
    }
}
