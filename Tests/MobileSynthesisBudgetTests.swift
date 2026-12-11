import XCTest
@testable import KokoroCoreML

final class MobileSynthesisBudgetTests: XCTestCase {
    func testLongPhonemePassageFitsPhoneBudgetWithoutDroppingWords() throws {
        let tokenizer = try Tokenizer.loadFromBundle()
        let phrase = "həlˈoʊ wˈɜːld, ðɪs ɪz ə lˈɒŋɡ sˈɛntəns wɪð mˈɛni wˈɜːdz. "
        let original = String(repeating: phrase, count: 8).trimmingCharacters(in: .whitespaces)
        let chunks = KokoroEngine.chunkPhonemes(original, maxPhonemes: KokoroEngine.phoneMaxTokens - 7)
        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertEqual(chunks.joined(separator: " "), original)
        for chunk in chunks {
            let tokens = tokenizer.encode(chunk, maxLength: Int.max)
            XCTAssertLessThanOrEqual(tokens.count, KokoroEngine.phoneMaxTokens)
            XCTAssertGreaterThan(tokens.count, 2)
        }
        XCTAssertLessThan(KokoroEngine.phoneMaxTokens, 128)
    }

    func testShortPhraseKeepsItsOriginalPhonemes() {
        let original = "həlˈoʊ wˈɜːld."
        XCTAssertEqual(KokoroEngine.chunkPhonemes(original, maxPhonemes: KokoroEngine.phoneMaxTokens - 7), [original])
    }
}
