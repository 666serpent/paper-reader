import XCTest
import Foundation
import PDFKit
import AppKit
import CoreText
@testable import ReaderCore

final class ReaderCoreTests: XCTestCase {
    func repository() throws -> LibraryRepository {
        try LibraryRepository(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }
    func fixture(_ name: String) -> URL { Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")! }
    func testEPUBReadingOrderImagesAndMetadata() throws {
        let repo = try repository(); defer { try? FileManager.default.removeItem(at: repo.directory) }
        let book = try BookImporter.read(fixture("illustrated.epub"), repository: repo)
        XCTAssertEqual(book.title, "An Illustrated Test"); XCTAssertEqual(book.author, "Test Author")
        XCTAssertEqual(book.chapters.map(\.title), ["Chapter One", "Chapter Two"])
        let blocks = book.chapters[0].blocks
        XCTAssertEqual(blocks.map(\.kind), [.heading, .paragraph, .image, .paragraph])
        XCTAssertEqual(blocks[1].text, "Hello & welcome. This is — a test.")
        XCTAssertFalse(blocks.map(\.text).joined().contains("do not speak"))
        XCTAssertNotNil(book.cover)
        XCTAssertTrue(FileManager.default.fileExists(atPath: repo.assetURL(bookID: book.id, asset: blocks[2].asset!)!.path))
        XCTAssertFalse(SpeechSegment.make(from: book.chapters[0]).contains { $0.text.contains("png") })
    }
    func testPersistenceRestoresVoicePositionAndBookmarks() throws {
        let repo = try repository(); defer { try? FileManager.default.removeItem(at: repo.directory) }
        var book = try BookImporter.read(fixture("illustrated.epub"), repository: repo)
        book.position = ReadingPosition(chapter: 1, segment: 1); book.speed = 1.5; book.voiceID = "af_heart"; book.bookmarks = [book.position]
        try repo.save([book]); let restored = try XCTUnwrap(repo.load().first)
        XCTAssertEqual(restored.position, book.position); XCTAssertEqual(restored.voiceID, "af_heart"); XCTAssertEqual(restored.speed, 1.5)
        XCTAssertEqual(restored.bookmarks, book.bookmarks); XCTAssertEqual(restored.chapters, book.chapters)
        XCTAssertNil(repo.assetURL(bookID: book.id, asset: "../../escape"))
    }
    func testLongUnicodeTextSurvivesChunking() throws {
        let original = String(repeating: "naïve café 👨‍👩‍👧‍👦 世界 ", count: 100)
        let pieces = SpeechSegment.splitLong(original, limit: 280)
        XCTAssertTrue(pieces.allSatisfy { $0.count <= 280 })
        XCTAssertEqual(pieces.joined(separator: " "), original.trimmingCharacters(in: .whitespacesAndNewlines))
        let noSpace = String(repeating: "界", count: 1000)
        XCTAssertEqual(SpeechSegment.splitLong(noSpace, limit: 280).joined(), noSpace)
    }
    func testDOCXAndPlainTextImport() throws {
        let repo = try repository(); defer { try? FileManager.default.removeItem(at: repo.directory) }
        let book = try BookImporter.read(fixture("example.docx"), repository: repo)
        XCTAssertEqual(book.chapters[0].blocks.map(\.text), ["Hello from Word.", "Second paragraph."])
        XCTAssertThrowsError(try BookImporter.fromText(" \n ", title: "Empty"))
        let text = try BookImporter.fromText("First paragraph.\n\nSecond paragraph.", title: "Notes")
        XCTAssertEqual(text.chapters[0].blocks.count, 2)
    }
    func testPDFKeepsPagesInOrder() throws {
        let repo = try repository(); defer { try? FileManager.default.removeItem(at: repo.directory) }
        let document = PDFDocument()
        for (index, string) in ["First page content.", "Second page content."].enumerated() {
            let data = NSMutableData()
            let consumer = CGDataConsumer(data: data as CFMutableData)!
            var box = CGRect(x: 0, y: 0, width: 300, height: 400)
            let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
            context.beginPDFPage(nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: 14)]))
            context.textPosition = CGPoint(x: 20, y: 300); CTLineDraw(line, context)
            context.endPDFPage(); context.closePDF()
            document.insert(PDFDocument(data: data as Data)!.page(at: 0)!, at: index)
        }
        let file = repo.directory.appendingPathComponent("sample.pdf"); XCTAssertTrue(document.write(to: file))
        let book = try BookImporter.read(file, repository: repo)
        XCTAssertEqual(book.chapters.count, 2)
        XCTAssertTrue(book.chapters[0].blocks[0].text.contains("First page")); XCTAssertTrue(book.chapters[1].blocks[0].text.contains("Second page"))
    }
    func testCorruptEPUBDoesNotCreateLibraryEntry() throws {
        let repo = try repository(); defer { try? FileManager.default.removeItem(at: repo.directory) }
        let file = repo.directory.appendingPathComponent("broken.epub"); try Data("not a zip".utf8).write(to: file)
        XCTAssertThrowsError(try BookImporter.read(file, repository: repo)); XCTAssertEqual(try repo.load().count, 0)
    }
}
