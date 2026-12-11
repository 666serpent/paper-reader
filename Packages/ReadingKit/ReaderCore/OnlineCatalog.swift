import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct OnlineSource: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case website, opds }
    public var id = UUID()
    public var name: String
    public var address: String
    public var mirrors: [String] = []
    public var kind: Kind
    public init(name: String, address: String, mirrors: [String] = [], kind: Kind = .website) { self.name = name; self.address = address; self.mirrors = mirrors; self.kind = kind }
    public var urls: [URL] { ([address] + mirrors).compactMap(Self.validURL) }
    public static let annasArchive = OnlineSource(name: "Anna’s Archive", address: "https://annas-archive.pk/", mirrors: ["https://annas-archive.gl/", "https://annas-archive.gd/"])
    public static func validURL(_ value: String) -> URL? {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }
}

public struct CatalogLink: Equatable, Sendable {
    public var href: String
    public var rel: String
    public var type: String
    public init(href: String, rel: String = "", type: String = "") { self.href = href; self.rel = rel; self.type = type }
}
public struct CatalogEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let author: String
    public let links: [CatalogLink]
    public func download(base: URL) -> URL? {
        links.first { $0.rel.hasPrefix("http://opds-spec.org/acquisition") && ["application/epub+zip", "application/pdf", "text/plain"].contains($0.type.components(separatedBy: ";")[0]) }.flatMap { CatalogParser.resolve($0.href, base: base) }
    }
    public func navigation(base: URL) -> URL? {
        links.first { $0.type.contains("opds") || $0.type.contains("atom+xml") }.flatMap { CatalogParser.resolve($0.href, base: base) }
    }
    public func cover(base: URL) -> URL? {
        links.first { $0.rel.contains("image") || $0.rel == "cover" }.flatMap { CatalogParser.resolve($0.href, base: base) }
    }
}
public struct CatalogPage: Sendable {
    public let title: String
    public let entries: [CatalogEntry]
    public let links: [CatalogLink]
    public func next(base: URL) -> URL? { links.first { $0.rel == "next" }.flatMap { CatalogParser.resolve($0.href, base: base) } }
    public var searchTemplate: String? { links.first { $0.rel == "search" }?.href }
}

public enum CatalogParser {
    public static func resolve(_ href: String, base: URL) -> URL? {
        guard let url = URL(string: href, relativeTo: base)?.absoluteURL, url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }
    public static func parse(_ data: Data, base: URL) throws -> CatalogPage {
        guard data.count <= 10_000_000 else { throw error("The catalog page is too large.") }
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            func links(_ raw: Any?) -> [CatalogLink] {
                (raw as? [[String: Any]] ?? []).compactMap { item in
                    guard let href = item["href"] as? String else { return nil }
                    let relations = (item["rel"] as? [String]) ?? [item["rel"] as? String ?? ""]
                    let rel = relations.first(where: { $0.hasPrefix("http://opds-spec.org/acquisition") }) ?? relations.first ?? ""
                    return CatalogLink(href: href, rel: rel, type: item["type"] as? String ?? "")
                }
            }
            func title(_ item: [String: Any]) -> String { item["title"] as? String ?? (item["metadata"] as? [String: Any])?["title"] as? String ?? "Untitled" }
            let groups = root["groups"] as? [[String: Any]] ?? []
            let publications = (root["publications"] as? [[String: Any]] ?? []) + groups.flatMap { $0["publications"] as? [[String: Any]] ?? [] }
            let navigation = (root["navigation"] as? [[String: Any]] ?? []) + groups.flatMap { $0["navigation"] as? [[String: Any]] ?? [] }
            guard root["publications"] != nil || root["navigation"] != nil || root["groups"] != nil else { throw error("This address is not an OPDS catalog.") }
            var entries = publications.map { item -> CatalogEntry in
                let meta = item["metadata"] as? [String: Any] ?? [:]
                let author: String
                if let names = meta["author"] as? [[String: Any]] { author = names.compactMap { $0["name"] as? String }.joined(separator: ", ") }
                else if let one = meta["author"] as? [String: Any] { author = one["name"] as? String ?? "" }
                else { author = meta["author"] as? String ?? "" }
                let all = links(item["links"]) + links(item["images"]).map { CatalogLink(href: $0.href, rel: "cover", type: $0.type) }
                return CatalogEntry(id: meta["identifier"] as? String ?? all.first?.href ?? title(item), title: title(item), author: author, links: all)
            }
            entries += navigation.compactMap { item in
                guard let href = item["href"] as? String else { return nil }
                return CatalogEntry(id: href, title: title(item), author: "", links: [CatalogLink(href: href, type: item["type"] as? String ?? "application/opds+json")])
            }
            for group in groups {
                if let first = links(group["links"]).first(where: { $0.rel == "self" || $0.type.contains("opds") }) {
                    let navigation = CatalogLink(href: first.href, type: first.type.isEmpty ? "application/opds+json" : first.type)
                    entries.append(CatalogEntry(id: first.href, title: title(group), author: "", links: [navigation]))
                }
            }
            return CatalogPage(title: title(root), entries: Array(entries.prefix(1000)), links: links(root["links"]))
        }
        let delegate = AtomCatalog()
        let parser = XMLParser(data: data); parser.delegate = delegate; parser.shouldResolveExternalEntities = false
        guard parser.parse(), delegate.isFeed else { throw error("This address did not return an OPDS feed. Try opening it as a website.") }
        return CatalogPage(title: delegate.title, entries: Array(delegate.entries.prefix(1000)), links: delegate.links)
    }
    public static func searchURL(template: String, query: String, base: URL) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed; allowed.remove(charactersIn: "&+=?#")
        let value = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        var path = template.replacingOccurrences(of: "{searchTerms}", with: value).replacingOccurrences(of: "{query}", with: value)
        if let range = path.range(of: #"\{\?[^}]+\}"#, options: .regularExpression) { path.replaceSubrange(range, with: "?query=" + value) }
        if let range = path.range(of: #"\{&[^}]+\}"#, options: .regularExpression) { path.replaceSubrange(range, with: "&query=" + value) }
        return resolve(path, base: base)
    }
    public static func openSearchTemplate(_ data: Data) -> String? {
        let delegate = AtomCatalog(); let parser = XMLParser(data: data); parser.delegate = delegate; parser.shouldResolveExternalEntities = false
        return parser.parse() ? delegate.openSearch : nil
    }
    private static func error(_ text: String) -> NSError { NSError(domain: "Still.Catalog", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
}

private final class AtomCatalog: NSObject, XMLParserDelegate {
    var isFeed = false
    var title = "Catalog"
    var entries: [CatalogEntry] = []
    var links: [CatalogLink] = []
    var openSearch: String?
    private var stack: [String] = []
    private var text = ""
    private var inEntry = false
    private var entryTitle = "", author = "", identifier = ""
    private var entryLinks: [CatalogLink] = []
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
        stack.append(name); text = ""
        if name == "feed" { isFeed = true }
        if name == "entry" { inEntry = true; entryTitle = ""; author = ""; identifier = ""; entryLinks = [] }
        if name == "link", let href = attributes["href"] {
            let link = CatalogLink(href: href, rel: attributes["rel"] ?? "", type: attributes["type"] ?? "")
            if inEntry { entryLinks.append(link) } else { links.append(link) }
        }
        if name == "Url", let template = attributes["template"], let type = attributes["type"], type.contains("opds") || type.contains("atom") { openSearch = template }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let name = stack.last ?? ""
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == "title" { if inEntry { entryTitle = clean } else { title = clean } }
        if inEntry, name == "name", stack.contains("author") { author += (author.isEmpty ? "" : ", ") + clean }
        if inEntry, name == "id" { identifier = clean }
        if name == "entry" {
            entries.append(CatalogEntry(id: identifier.isEmpty ? entryLinks.first?.href ?? UUID().uuidString : identifier, title: entryTitle.isEmpty ? "Untitled" : entryTitle, author: author, links: entryLinks)); inEntry = false
        }
        _ = stack.popLast(); text = ""
    }
}
