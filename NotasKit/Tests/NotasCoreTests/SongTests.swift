import XCTest
@testable import NotasCore

final class SongTests: XCTestCase {
    func testEmptySongTrimsFieldsAndCollapsesCRLF() {
        let song = emptySong(
            SongDraft(title: "  Corazón de Luna ", artist: " Los Marcianos ", lyrics: "una\r\ndos  ", tags: [" Misa ", "", "  "]),
            now: 1000
        )
        XCTAssertEqual(song.title, "Corazón de Luna")
        XCTAssertEqual(song.artist, "Los Marcianos")
        XCTAssertEqual(song.lyrics, "una\ndos")
        XCTAssertEqual(song.tags, ["Misa"])
        XCTAssertEqual(song.createdAt, 1000)
        XCTAssertEqual(song.updatedAt, 1000)
    }

    func testEmptySongKeepsTheDraftIDWhenEditing() {
        let song = emptySong(SongDraft(id: "s-1", title: "T", lyrics: "L"), now: 500)
        XCTAssertEqual(song.id, "s-1")
        XCTAssertTrue(song.artist.isEmpty)
    }

    func testNewIdsAreUnique() {
        XCTAssertNotEqual(newId(now: 1), newId(now: 1))
    }
}
