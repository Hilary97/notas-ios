import XCTest
@testable import NotasCore

final class EditorDraftTests: XCTestCase {
    private final class MemoryStore: EditorDraftStore, @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: String] = [:]

        func string(forKey key: String) -> String? {
            lock.lock()
            defer { lock.unlock() }
            return values[key]
        }

        func set(_ value: String?, forKey key: String) {
            lock.lock()
            defer { lock.unlock() }
            if let value {
                values[key] = value
            } else {
                values.removeValue(forKey: key)
            }
        }

        var rawValue: String? {
            lock.lock()
            defer { lock.unlock() }
            return values[Self.key]
        }

        static let key = editorDraftKey("s1")
    }

    private var store: MemoryStore!

    override func setUp() {
        store = MemoryStore()
    }

    private func stored(_ text: String) {
        store.set(text, forKey: MemoryStore.key)
    }

    private func draft() -> EditorDraft {
        EditorDraft(title: "T", artist: "A", tags: ["rock"], lyrics: "L1\nL2")
    }

    func testDraftKeyUsesTheSongIdOrNew() {
        XCTAssertEqual(editorDraftKey(nil), "letras.editorDraft.new")
        XCTAssertEqual(editorDraftKey("s1"), "letras.editorDraft.s1")
        XCTAssertEqual(MemoryStore.key, "letras.editorDraft.s1")
    }

    func testRoundTripsADraftThroughSaveAndLoad() {
        let original = draft()
        saveEditorDraft(MemoryStore.key, original, in: store)
        XCTAssertEqual(loadEditorDraft(MemoryStore.key, in: store), original)
    }

    func testMissingOrUnparseableStoredPayloadFallsBackToNil() {
        XCTAssertNil(loadEditorDraft(MemoryStore.key, in: store), "no draft stored")
        stored("no soy json")
        XCTAssertNil(loadEditorDraft(MemoryStore.key, in: store))
        stored("[1,2]")
        XCTAssertNil(loadEditorDraft(MemoryStore.key, in: store))
    }

    func testInvalidStoredTypesFallBackToNil() {
        stored("{\"title\":5,\"artist\":\"A\",\"tags\":[],\"lyrics\":\"L\"}")
        XCTAssertNil(loadEditorDraft(MemoryStore.key, in: store))
        stored("{\"title\":\"T\",\"artist\":null,\"tags\":[],\"lyrics\":\"L\"}")
        XCTAssertNil(loadEditorDraft(MemoryStore.key, in: store))
        stored("{\"title\":\"T\",\"artist\":\"A\",\"tags\":\"nope\",\"lyrics\":\"L\"}")
        XCTAssertNil(loadEditorDraft(MemoryStore.key, in: store))
    }

    func testTagsArrayFiltersNonStringEntriesButKeepsStrings() {
        stored("{\"title\":\"T\",\"artist\":\"A\",\"tags\":[\"rock\",5,null,\"pop\"],\"lyrics\":\"L\"}")
        let loaded = loadEditorDraft(MemoryStore.key, in: store)
        XCTAssertEqual(loaded?.tags, ["rock", "pop"])
        XCTAssertEqual(loaded?.title, "T")
        XCTAssertEqual(loaded?.artist, "A")
        XCTAssertEqual(loaded?.lyrics, "L")
    }

    private func savedSong() -> Song {
        Song(id: "s1", title: "T", artist: "A", lyrics: "L1\nL2", tags: ["rock", "pop"], createdAt: 1, updatedAt: 2)
    }

    func testCleanDraftAgainstItsSavedSongIsNotDirty() {
        let song = savedSong()
        let same = SongDraft(id: "s1", title: song.title, artist: song.artist, lyrics: song.lyrics, tags: song.tags)
        XCTAssertFalse(isEditorDirty(same, saved: song))
    }

    func testAnyFieldDifferenceIsDirty() {
        let song = savedSong()
        func with(_ change: (inout SongDraft) -> Void) -> SongDraft {
            var draft = SongDraft(id: "s1", title: song.title, artist: song.artist, lyrics: song.lyrics, tags: song.tags)
            change(&draft)
            return draft
        }
        XCTAssertTrue(isEditorDirty(with { $0.title = "Otro" }, saved: song))
        XCTAssertTrue(isEditorDirty(with { $0.artist = "Otro" }, saved: song))
        XCTAssertTrue(isEditorDirty(with { $0.lyrics = "otra letra" }, saved: song))
        XCTAssertTrue(isEditorDirty(with { $0.tags = ["pop", "rock"] }, saved: song), "tag order matters")
        XCTAssertTrue(isEditorDirty(with { $0.tags = ["rock"] }, saved: song))
    }

    func testNewSongComparesAgainstEmptyValues() {
        XCTAssertTrue(isEditorDirty(SongDraft(title: "algo"), saved: nil))
        XCTAssertFalse(isEditorDirty(SongDraft(), saved: nil))
    }

    func testClearOnSaveRemovesTheStoredDraft() {
        saveEditorDraft(MemoryStore.key, draft(), in: store)
        XCTAssertNotNil(store.rawValue)
        clearEditorDraft(MemoryStore.key, in: store)
        XCTAssertNil(store.rawValue)
        XCTAssertNil(loadEditorDraft(MemoryStore.key, in: store))
    }

    func testSaveOverwritesAnOlderDraftUnderTheSameKey() {
        saveEditorDraft(MemoryStore.key, draft(), in: store)
        let next = EditorDraft(title: "T2", artist: "", tags: [], lyrics: "")
        saveEditorDraft(MemoryStore.key, next, in: store)
        XCTAssertEqual(loadEditorDraft(MemoryStore.key, in: store), next)
    }
}
