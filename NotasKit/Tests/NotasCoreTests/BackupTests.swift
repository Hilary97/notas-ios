import XCTest
@testable import NotasCore

final class BackupTests: XCTestCase {
    private func song(_ id: String = "a", title: String = "Canción", tags: [String] = ["rock"]) -> Song {
        Song(
            id: id,
            title: title,
            artist: "Artista",
            lyrics: "línea uno\nlínea dos",
            tags: tags,
            createdAt: 1,
            updatedAt: 2
        )
    }

    private func json(_ value: Any) -> Data {
        try! JSONSerialization.data(withJSONObject: value, options: [])
    }

    func testRoundTripsSongsThroughSerializeAndParse() throws {
        let songs = [
            song(),
            song("b", title: "Otra", tags: []),
        ]
        let parsed = try parseBackup(serializeBackup(songs: songs, exportedAt: 1234))
        XCTAssertEqual(parsed.songs, songs)
        XCTAssertEqual(parsed.skipped, 0)
    }

    func testRejectsTextThatIsNotABackupDocument() {
        for input in ["no soy json", "{\"foo\":1}", "{\"version\":1,\"songs\":\"nope\"}"] {
            XCTAssertThrowsError(try parseBackup(input)) { error in
                XCTAssertEqual(error as? BackupError, input.contains("\"songs\":\"nope\"") || input.hasPrefix("{\"foo") ? .notEnvelope : .notJSON)
                XCTAssertTrue(error.localizedDescription.lowercased().contains("backup"))
            }
        }
    }

    func testKeepsTheValidEntriesAndCountsTheMalformedOnes() throws {
        let doc = json([
            "version": 1,
            "songs": [
                ["id": "a", "title": "Canción", "artist": "Artista", "lyrics": "x", "tags": ["rock"], "createdAt": 1, "updatedAt": 2],
                ["id": "sin-titulo", "lyrics": "x"],
                ["id": "b", "title": "Ok sin artista", "lyrics": "y", "createdAt": 3, "updatedAt": 3],
                NSNull(),
                42,
            ],
        ])
        let parsed = try parseBackup(doc)
        XCTAssertEqual(parsed.songs.map(\.id), ["a", "b"])
        XCTAssertEqual(parsed.skipped, 3)
    }

    func testNormalizesLineEndingsWhitespaceAndMissingTags() throws {
        let doc = json([
            "version": 1,
            "songs": [["id": "x", "title": "  T  ", "artist": "  ", "lyrics": "a\r\nb  ", "createdAt": 1, "updatedAt": 2]],
        ])
        let parsed = try parseBackup(doc)
        XCTAssertEqual(parsed.songs[0].id, "x")
        XCTAssertEqual(parsed.songs[0].title, "T")
        XCTAssertEqual(parsed.songs[0].artist, "")
        XCTAssertEqual(parsed.songs[0].lyrics, "a\nb")
        XCTAssertEqual(parsed.songs[0].tags, [])
    }

    func testExportsAStableEnvelopeWithVersionAndTimestamp() throws {
        let raw = try JSONSerialization.jsonObject(with: Data(serializeBackup(songs: [song()], exportedAt: 1234).utf8)) as? [String: Any]
        XCTAssertNotNil(raw)
        XCTAssertEqual(raw?["app"] as? String, "letras")
        XCTAssertEqual(raw?["version"] as? Int, 1)
        XCTAssertEqual(raw?["exportedAt"] as? Double, 1234)
        XCTAssertEqual((raw?["songs"] as? [Any])?.count, 1)
    }

    func testSerializesAPrettyPrintedDocument() {
        let text = serializeBackup(songs: [song()], exportedAt: 1)
        XCTAssertTrue(text.contains("\n  \"app\""), "expected an indented document, got \(text)")
        XCTAssertTrue(text.hasPrefix("{"))
    }

    func testUpdatedAtFallsBackToCreatedAt() throws {
        let doc = json([
            "version": 1,
            "songs": [
                ["id": "a", "title": "Sin updatedAt", "createdAt": 7],
                ["id": "c", "title": "Cero updatedAt", "createdAt": 5, "updatedAt": 0],
            ],
        ])
        let parsed = try parseBackup(doc)
        XCTAssertEqual(parsed.songs[0].createdAt, 7)
        XCTAssertEqual(parsed.songs[0].updatedAt, 7)
        XCTAssertEqual(parsed.songs[1].createdAt, 5)
        XCTAssertEqual(parsed.songs[1].updatedAt, 5)
    }

    func testNumbersBeyondDoubleRangeAreRejectedLikeNonFiniteTimestamps() {
        // JSONSerialization refuses to read numbers outside the Double range
        // (`1e999` parses as Infinity on the web), so such a document is
        // rejected as invalid JSON; the finite guard in backupTime still
        // protects any number that slips through another path.
        let raw = "{\"version\":1,\"songs\":[{\"id\":\"b\",\"title\":\"No finito\",\"createdAt\":1e999,\"updatedAt\":2}]}"
        XCTAssertThrowsError(try parseBackup(raw)) { error in
            XCTAssertEqual(error as? BackupError, .notJSON)
        }
    }

    func testTagsFilterNonStringsAndBlankEntries() throws {
        let doc = json([
            "version": 1,
            "songs": [["id": "x", "title": "T", "tags": ["rock", 5, NSNull(), "  ", "pop"]]],
        ])
        let parsed = try parseBackup(doc)
        XCTAssertEqual(parsed.songs[0].tags, ["rock", "pop"])
    }

    func testExportFileNameUsesTheLocalDate() {
        var parts = DateComponents()
        parts.year = 2025
        parts.month = 3
        parts.day = 7
        let date = Calendar.current.date(from: parts)!
        XCTAssertEqual(backupFileName(now: date), "letras-2025-03-07.json")
    }
}
