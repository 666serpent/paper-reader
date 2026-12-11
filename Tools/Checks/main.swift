import Foundation
import PDFKit
import AppKit
import CoreText
import ReaderCore

func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw NSError(domain: "ReaderChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    print("PASS \(message)")
}
let project = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
let fixtures = project.appendingPathComponent("Tests/Fixtures")
let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("StillChecks-" + UUID().uuidString)
defer { try? FileManager.default.removeItem(at: scratch) }
let repo = try LibraryRepository(directory: scratch)
var book = try BookImporter.read(fixtures.appendingPathComponent("illustrated.epub"), repository: repo)
try check(book.title == "An Illustrated Test" && book.author == "Test Author", "EPUB metadata")
try check(book.chapters.map(\.title) == ["Chapter One", "Chapter Two"], "EPUB spine order")
let blocks = book.chapters[0].blocks
try check(blocks.map(\.kind) == [.heading, .paragraph, .image, .paragraph], "Inline image kept in its chapter")
try check(blocks[1].text == "Hello & welcome. This is — a test.", "HTML entities decoded")
try check(!blocks.map(\.text).joined().contains("do not speak"), "Scripts excluded from speech")
try check(book.cover != nil && FileManager.default.fileExists(atPath: repo.assetURL(bookID: book.id, asset: blocks[2].asset!)!.path), "EPUB artwork stored locally")
book.position = ReadingPosition(chapter: 1, segment: 1); book.voiceID = "af_heart"; book.speed = 1.5; book.bookmarks = [book.position]
try repo.save([book]); let restored = try repo.load()[0]
try check(restored.chapters == book.chapters && restored.position == book.position && restored.voiceID == "af_heart" && restored.bookmarks == book.bookmarks && restored.speed == 1.5, "Library reload preserves text, position, voice, speed and bookmarks")
try check(repo.assetURL(bookID: book.id, asset: "../../escape") == nil, "Artwork paths cannot escape library")
let unicode = String(repeating: "naïve café 👨‍👩‍👧‍👦 世界 ", count: 100)
let pieces = SpeechSegment.splitLong(unicode, limit: 280)
try check(pieces.allSatisfy { $0.count <= 280 } && pieces.joined(separator: " ") == unicode.trimmingCharacters(in: .whitespacesAndNewlines), "Long Unicode text chunks without text loss")
let word = try BookImporter.read(fixtures.appendingPathComponent("example.docx"), repository: repo)
try check(word.chapters[0].blocks.map(\.text) == ["Hello from Word.", "Second paragraph."], "DOCX paragraphs")
let txt = try BookImporter.fromText("First paragraph.\n\nSecond paragraph.", title: "Notes")
try check(txt.chapters[0].blocks.count == 2, "Pasted text paragraphs")
var emptyRejected = false
 do { _ = try BookImporter.fromText(" \n ", title: "Empty") } catch { emptyRejected = true }
try check(emptyRejected, "Empty text rejected")
let data = NSMutableData(); let consumer = CGDataConsumer(data: data as CFMutableData)!
var box = CGRect(x: 0, y: 0, width: 300, height: 400)
let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
for string in ["First page content.", "Second page content."] {
 context.beginPDFPage(nil); context.textPosition = CGPoint(x: 20, y: 300)
 let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: 14)]))
 CTLineDraw(line, context); context.endPDFPage()
}
context.closePDF()
let pdfURL = scratch.appendingPathComponent("sample.pdf"); try (data as Data).write(to: pdfURL)
let pdf = try BookImporter.read(pdfURL, repository: repo)
try check(pdf.chapters.count == 2 && pdf.chapters[0].blocks[0].text.contains("First page") && pdf.chapters[1].blocks[0].text.contains("Second page"), "PDF text extracted in page order")
let broken = scratch.appendingPathComponent("broken.epub"); try Data("not a zip".utf8).write(to: broken)
var corruptRejected = false
 do { _ = try BookImporter.read(broken, repository: repo) } catch { corruptRejected = true }
try check(corruptRejected, "Corrupt EPUB rejected")
print("ALL DOCUMENT AND STORAGE CHECKS PASSED")
