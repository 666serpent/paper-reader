import XCTest
@testable import KokoroCoreML

final class MobileSynthesisBudgetTests: XCTestCase {
    func testBoundaryOnlyChunksNeverReachCoreMLAndSpokenTokensSurvive() throws {
        let tokenizer = try Tokenizer.loadFromBundle()
        XCTAssertEqual(tokenizer.encode("\\📖\u{200B}", maxLength: Int.max).count, 2)
        XCTAssertTrue(tokenizer.encodeChunks(["", " ", "\\", "📖"], maxLength: 96).isEmpty)
        let speech = ["həlˈoʊ", "wˈɜːld"]
        let chunks = tokenizer.encodeChunks(["\\", speech[0], "📖", speech[1]], maxLength: 96)
        XCTAssertTrue(chunks.allSatisfy { (3...96).contains($0.count) })
        XCTAssertEqual(chunks.flatMap { $0.dropFirst().dropLast() }, speech.flatMap { tokenizer.encode($0).dropFirst().dropLast() })
        XCTAssertEqual(tokenizer.encodeChunks(["a"], maxLength: 96).first?.count, 3)
    }
    func testLongPhonemePassageFitsPhoneBudgetWithoutDroppingWords() throws {
        let tokenizer = try Tokenizer.loadFromBundle()
        let phrase = "həlˈoʊ wˈɜːld, ðɪs ɪz ə lˈɒŋɡ sˈɛntəns wɪð mˈɛni wˈɜːdz. "
        let original = String(repeating: phrase, count: 8).trimmingCharacters(in: .whitespaces)
        let chunks = KokoroEngine.chunkPhonemes(original, maxPhonemes: KokoroEngine.maxTokens - 7)
        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertEqual(chunks.joined(separator: " "), original)
        for chunk in chunks {
            let tokens = tokenizer.encode(chunk, maxLength: Int.max)
            XCTAssertLessThanOrEqual(tokens.count, KokoroEngine.maxTokens)
            XCTAssertGreaterThan(tokens.count, 2)
        }
    }

    func testSpeechTooLongForOnePredictionIsSplitAtPunctuationWithoutLosingTokens() throws {
        let tokenizer = try Tokenizer.loadFromBundle()
        for (text, mark) in [("wˈʌn tˈuː, θɹˈiː fˈɔːɹ fˈaɪv", ","), ("wˈʌn tˈuː θɹˈiː fˈɔːɹ fˈaɪv", " ")] {
            let tokens = tokenizer.encode(text, maxLength: Int.max), halves = Array(KokoroEngine.halves(of: tokens))
            XCTAssertEqual(halves.count, 2)
            XCTAssertEqual(halves.flatMap { $0.dropFirst().dropLast() }, Array(tokens.dropFirst().dropLast()))
            XCTAssertEqual(halves[0].dropLast().last, tokenizer.encode(mark, maxLength: Int.max)[1])
            XCTAssertTrue(halves.allSatisfy { $0.first == Tokenizer.bosId && $0.last == Tokenizer.eosId })
        }
    }

    func testShortPhraseKeepsItsOriginalPhonemes() {
        let original = "həlˈoʊ wˈɜːld."
        XCTAssertEqual(KokoroEngine.chunkPhonemes(original, maxPhonemes: KokoroEngine.maxTokens - 7), [original])
    }
}
