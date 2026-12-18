import XCTest
@testable import NotasCore

final class HighlightTests: XCTestCase {
    private func range(_ start: Int, _ end: Int) -> MatchRange { MatchRange(start: start, end: end) }

    func testPointsAtTheOriginalTextAccentsIncluded() {
        let text = "CancióN de ciudad"
        XCTAssertEqual(matchRanges(text, ["cancion"]), [range(0, 7)])
        XCTAssertEqual(matchRanges(text, ["ciudad"]), [range(11, 17)])
    }

    func testReturnsEveryOccurrenceAndMergesNothing() {
        XCTAssertEqual(matchRanges("luna llena, luna", ["luna"]), [range(0, 4), range(12, 16)])
    }

    func testIgnoresPunctuationBetweenLettersOfTheQueryWordBoundaries() {
        XCTAssertEqual(matchRanges("amor, amor", ["amor"]), [range(0, 4), range(6, 10)])
    }

    func testReturnsNoRangesForEmptyOrUnmatchedInput() {
        XCTAssertEqual(matchRanges("texto", []), [])
        XCTAssertEqual(matchRanges("texto", ["nada"]), [])
        XCTAssertEqual(matchRanges("", ["luna"]), [])
    }

    func testMergesOverlappingRanges() {
        // "a" and "ab" both hit at 0; mid-word occurrences are skipped.
        XCTAssertEqual(matchRanges("abab", ["a", "ab"]), [range(0, 2)])
        XCTAssertEqual(matchRanges("luna llena", ["luna", "lun"]), [range(0, 4)])
    }

    func testSplitsIntoAlternatingPlainAndMatchedSegments() {
        XCTAssertEqual(
            splitByMatches("luna llena, luna", ["luna"]),
            [
                Segment(text: "luna", hit: true),
                Segment(text: " llena, ", hit: false),
                Segment(text: "luna", hit: true),
            ]
        )
    }

    func testSplitsWithoutMatchesIntoASinglePlainSegment() {
        XCTAssertEqual(splitByMatches("texto", []), [Segment(text: "texto", hit: false)])
        XCTAssertEqual(splitByMatches("texto", ["nada"]), [Segment(text: "texto", hit: false)])
    }

    func testSplitsCarryTheOriginalCharactersAroundEachHit() {
        let parts = splitByMatches("CancióN de ciudad", ["ciudad"])
        XCTAssertEqual(parts, [
            Segment(text: "CancióN de ", hit: false),
            Segment(text: "ciudad", hit: true),
        ])
        XCTAssertEqual(parts.map(\.text).joined(), "CancióN de ciudad")
    }
}
