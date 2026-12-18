import XCTest
@testable import NotasCore

final class NormalizeTests: XCTestCase {
    func testAccentsAndCaseFold() {
        XCTAssertEqual(normalize("Canción"), "cancion")
        XCTAssertEqual(normalize("ÑANDÚ"), "nandu")
        XCTAssertEqual(normalize("Árbol Ñoño"), "arbol nono")
    }

    func testPunctuationCollapsesToSingleSpaces() {
        XCTAssertEqual(normalize("Hola,  mundo!! (ya)"), "hola mundo ya")
        XCTAssertEqual(normalize("  ...  "), "")
        XCTAssertEqual(normalize("a-b"), "a b")
    }

    func testOrdinalIndicatorsVanish() {
        XCTAssertEqual(normalize("1º lugar"), "1 lugar")
        XCTAssertEqual(normalize("2ª vez"), "2 vez")
    }

    func testTokenizeSplitsOnNormalizedSpaces() {
        XCTAssertEqual(tokenize("Corazón de Luna"), ["corazon", "de", "luna"])
        XCTAssertEqual(tokenize("   "), [])
    }

    func testNormalizeCharDropsDiacritics() {
        XCTAssertEqual(normalizeChar("á"), "a")
        XCTAssertEqual(normalizeChar("Ñ"), "n")
        XCTAssertEqual(normalizeChar("º"), "")
    }
}
