import Foundation
import Observation
import NotasCore

enum EditorTarget: Identifiable, Equatable {
    case new
    case existing(Song)

    var id: String {
        switch self {
        case .new: return "new"
        case .existing(let song): return song.id
        }
    }
}

/// `UserDefaults` adapter for the editor drafts seam.
final class DefaultsDraftStore: EditorDraftStore, @unchecked Sendable {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func string(forKey key: String) -> String? {
        defaults.string(forKey: key)
    }

    func set(_ value: String?, forKey key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// Library state, preferences and the small amount of navigation the screens
/// share. Everything persists locally: the JSON store for lyrics, UserDefaults
/// for preferences and drafts.
@MainActor
@Observable
final class AppModel {
    private let store: SongStore
    private let defaults: UserDefaults
    let draftStore: EditorDraftStore

    var prefs: Prefs
    private(set) var songs: [Song] = []
    private(set) var index = SearchIndex(songs: [])

    var query: String = ""
    var tagFilter: String? = nil

    var selectedSongID: String? = nil
    var eventMode = false

    var selecting = false
    var selected: Set<String> = []

    var editorTarget: EditorTarget? = nil
    var showImporter = false

    var toast: String? = nil
    private var lastDeleted: [Song] = []
    private var toastTask: Task<Void, Never>? = nil

    init(store: SongStore? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.draftStore = DefaultsDraftStore(defaults: defaults)
        if let store {
            self.store = store
        } else {
            let base = (try? FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )) ?? FileManager.default.temporaryDirectory
            self.store = SongStore(directory: base.appendingPathComponent("notas", isDirectory: true))
        }
        self.prefs = Prefs.load(from: defaults)
        reload()
    }

    var palette: Palette { Palette.of(prefs.theme) }

    // MARK: Library

    private func reload() {
        let rows = store.list().sorted { lhs, rhs in
            lhs.updatedAt == rhs.updatedAt ? lhs.title < rhs.title : lhs.updatedAt > rhs.updatedAt
        }
        songs = rows
        index = SearchIndex(songs: rows)
    }

    var results: [SearchHit] {
        search(index, query, tagFilter: tagFilter)
    }

    var activeQuery: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || tagFilter != nil
    }

    var currentSong: Song? {
        guard let id = selectedSongID else { return nil }
        return songs.first { $0.id == id }
    }

    /// The ten most used tags, by count then name.
    var tags: [String] {
        var counts: [String: Int] = [:]
        for song in songs {
            for tag in song.tags { counts[tag, default: 0] += 1 }
        }
        return counts.keys.sorted { lhs, rhs in
            let left = counts[lhs] ?? 0
            let right = counts[rhs] ?? 0
            return left == right ? lhs.localizedCompare(rhs) == .orderedAscending : left > right
        }.prefix(10).map { $0 }
    }

    var allTags: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for song in songs {
            for tag in song.tags where seen.insert(tag).inserted {
                out.append(tag)
            }
        }
        return out.sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    // MARK: Navigation

    func open(_ song: Song) {
        selectedSongID = song.id
        eventMode = false
        prefs.lastSongID = song.id
        savePrefs()
    }

    func back() {
        eventMode = false
        selectedSongID = nil
    }

    func toggleTag(_ tag: String) {
        tagFilter = tagFilter == tag ? nil : tag
    }

    func enterEventMode() {
        eventMode = true
    }

    func exitEventMode() {
        eventMode = false
    }

    // MARK: Preferences

    private func savePrefs() {
        prefs.save(to: defaults)
    }

    func setFontSize(_ size: Double) {
        prefs.fontSize = Prefs.clampSize(size)
        savePrefs()
    }

    func setListFontSize(_ size: Double) {
        prefs.listFontSize = Prefs.clampListSize(size)
        savePrefs()
    }

    func setScrollSpeed(_ speed: Double) {
        prefs.scrollSpeed = Prefs.clampScrollSpeed(speed)
        savePrefs()
    }

    func toggleTheme() {
        prefs.theme = prefs.theme == .light ? .dark : .light
        savePrefs()
    }

    // MARK: Editing

    /// Saves a draft, keeping the original creation time when the id existed.
    func save(_ draft: SongDraft) throws {
        let existing = draft.id.flatMap { store.get($0) }
        let now = Date().timeIntervalSince1970 * 1000
        var song = emptySong(draft, now: now)
        // Keep the original creation time: the id identifies the same song.
        if let existing { song.createdAt = existing.createdAt }
        store.put(song)
        clearEditorDraft(editorDraftKey(draft.id), in: draftStore)
        reload()
        editorTarget = nil
        showToast(existing == nil ? "Letra guardada" : "Letra actualizada")
    }

    func delete(_ song: Song) {
        store.del(song.id)
        clearEditorDraft(editorDraftKey(song.id), in: draftStore)
        lastDeleted = [song]
        if selectedSongID == song.id { selectedSongID = nil }
        if let last = prefs.lastSongID, last == song.id { prefs.lastSongID = nil; savePrefs() }
        editorTarget = nil
        reload()
        showToast("1 letra borrada", undoable: true)
    }

    func deleteSelected() {
        let ids = selected.filter { id in results.contains { $0.song.id == id } }
        let removed = songs.filter { ids.contains($0.id) }
        guard !removed.isEmpty else { return }
        _ = store.bulkDelete(Array(ids))
        for song in removed { clearEditorDraft(editorDraftKey(song.id), in: draftStore) }
        lastDeleted = removed
        if let last = prefs.lastSongID, ids.contains(last) { prefs.lastSongID = nil; savePrefs() }
        if let open = selectedSongID, ids.contains(open) { selectedSongID = nil }
        selected.removeAll()
        selecting = false
        reload()
        showToast("\(removed.count) letra\(removed.count == 1 ? "" : "s") borrada\(removed.count == 1 ? "" : "s")", undoable: true)
    }

    var canUndo: Bool { !lastDeleted.isEmpty }

    func undoDelete() {
        guard !lastDeleted.isEmpty else { return }
        let restored = lastDeleted
        lastDeleted = []
        _ = store.bulkMerge(restored)
        reload()
        toast = nil
        showToast(restored.count == 1 ? "1 letra restaurada" : "\(restored.count) letras restauradas")
    }

    // MARK: Import and export

    @discardableResult
    func merge(_ incoming: [Song]) -> MergeResult {
        let result = store.bulkMerge(incoming)
        reload()
        return result
    }

    func exportBackup() -> String {
        serializeBackup(songs: songs)
    }

    // MARK: Toast

    func showToast(_ message: String, undoable: Bool = false) {
        toastTask?.cancel()
        if !undoable { lastDeleted = [] }
        toast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}
