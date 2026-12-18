import XCTest
@testable import NotasCore

final class SongStoreTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("notas-store-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    private func song(_ id: String, title: String = "T", updatedAt: Double, createdAt: Double? = nil) -> Song {
        Song(id: id, title: title, artist: "", lyrics: "L", tags: [], createdAt: createdAt ?? updatedAt, updatedAt: updatedAt)
    }

    func testPutGetAndListAreOrderedNewestFirst() {
        let store = SongStore(directory: dir)
        store.put(song("a", updatedAt: 100))
        store.put(song("b", updatedAt: 300))
        store.put(song("c", updatedAt: 200))
        XCTAssertEqual(store.list().map(\.id), ["b", "c", "a"])
        XCTAssertEqual(store.get("b")?.id, "b")
        XCTAssertNil(store.get("missing"))
        XCTAssertEqual(store.count(), 3)
    }

    func testDeleteRemovesOneAndBulkDeleteCountsTheIds() {
        let store = SongStore(directory: dir)
        store.put(song("a", updatedAt: 1))
        store.put(song("b", updatedAt: 2))
        store.put(song("c", updatedAt: 3))
        store.del("b")
        XCTAssertNil(store.get("b"))
        XCTAssertEqual(store.bulkDelete(["a", "c"]), 2)
        XCTAssertEqual(store.bulkDelete([]), 0)
        XCTAssertEqual(store.count(), 0)
    }

    func testBulkMergeAddsUpdatesSkipsAndKeepsCreatedAt() {
        let store = SongStore(directory: dir)
        store.put(song("a", title: "old", updatedAt: 100, createdAt: 50))
        let result = store.bulkMerge([
            song("a", title: "new", updatedAt: 200, createdAt: 999),
            song("a", title: "stale", updatedAt: 100),
            song("b", title: "fresh", updatedAt: 150),
        ])
        XCTAssertEqual(result, MergeResult(added: 1, updated: 1, skipped: 1))
        XCTAssertEqual(store.get("a")?.title, "new")
        XCTAssertEqual(store.get("a")?.createdAt, 50)
        XCTAssertEqual(store.get("b")?.title, "fresh")
        XCTAssertEqual(store.bulkMerge([]), MergeResult())
    }

    func testClearEmptiesTheLibrary() {
        let store = SongStore(directory: dir)
        store.put(song("a", updatedAt: 1))
        store.clear()
        XCTAssertEqual(store.count(), 0)
        XCTAssertTrue(store.list().isEmpty)
    }

    func testLibrarySurvivesReopening() {
        let first = SongStore(directory: dir)
        first.put(song("a", title: "Guardada", updatedAt: 10))
        let second = SongStore(directory: dir)
        XCTAssertEqual(second.get("a")?.title, "Guardada")
        XCTAssertEqual(second.count(), 1)
    }

    func testCorruptFileLoadsAsAnEmptyLibrary() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("songs.json"))
        let store = SongStore(directory: dir)
        XCTAssertEqual(store.count(), 0)
    }

    func testSongJSONMatchesTheWebBackupShape() throws {
        let song = self.song("a", title: "T", updatedAt: 100, createdAt: 90)
        let data = try JSONEncoder().encode([song])
        let rows = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        XCTAssertEqual(Set(rows[0].keys), ["id", "title", "artist", "lyrics", "tags", "createdAt", "updatedAt"])
    }
}
