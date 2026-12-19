import XCTest
@testable import NotasCore

final class SongColorTests: XCTestCase {
    func testSlotIsStableForTheSameId() {
        let id = "8f2b1c4e-7a9d-4e2a-9c1b-3d5f6a7b8c9d"
        let first = SongColor.slot(for: id)
        for _ in 0..<5 {
            XCTAssertEqual(SongColor.slot(for: id), first)
        }
    }

    func testSlotStaysInsideThePaletteRange() {
        for index in 0..<200 {
            let slot = SongColor.slot(for: "song-\(index)")
            XCTAssertTrue((0..<SongColor.slotCount).contains(slot), "slot \(slot) fuera de rango")
        }
        XCTAssertTrue((0..<SongColor.slotCount).contains(SongColor.slot(for: "")))
    }

    func testIdsSpreadAcrossMostOfThePalette() {
        let slots = Set((0..<200).map { SongColor.slot(for: "song-\($0)") })
        XCTAssertGreaterThanOrEqual(slots.count, 8, "200 ids deberían repartirse en casi toda la paleta")
    }

    func testNewSongsGetAValidColorFromTheirOwnId() {
        let a = emptySong(SongDraft(title: "A", artist: "", lyrics: "x", tags: []), now: 1)
        let b = emptySong(SongDraft(title: "B", artist: "", lyrics: "y", tags: []), now: 1)
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertTrue((0..<SongColor.slotCount).contains(SongColor.slot(for: a.id)))
        XCTAssertTrue((0..<SongColor.slotCount).contains(SongColor.slot(for: b.id)))
    }
}
