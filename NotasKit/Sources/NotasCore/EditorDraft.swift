import Foundation

/// What the editor holds as a locally persisted draft: one per lyric, keyed by
/// its id (`new` while it has not been saved yet), so closing the editor never
/// loses what was typed.
public struct EditorDraft: Equatable, Sendable, Codable {
    public var title: String
    public var artist: String
    public var tags: [String]
    public var lyrics: String

    public init(title: String = "", artist: String = "", tags: [String] = [], lyrics: String = "") {
        self.title = title
        self.artist = artist
        self.tags = tags
        self.lyrics = lyrics
    }
}

/// `letras.editorDraft.<songId>`, or `letras.editorDraft.new` when the lyric
/// has not been saved yet.
public func editorDraftKey(_ songId: String?) -> String {
    "letras.editorDraft.\(songId ?? "new")"
}

/// Minimal key-value seam so drafts are testable without UserDefaults; the
/// app layer can conform `UserDefaults` to it.
public protocol EditorDraftStore: AnyObject, Sendable {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
}

/// Loads a stored draft, or nil when there is none or it does not parse.
/// Like the web loader, a draft whose title/artist/lyrics are not strings or
/// whose tags are not an array is rejected wholesale; non-string entries
/// inside the tags array are filtered out.
public func loadEditorDraft(_ key: String, in store: some EditorDraftStore) -> EditorDraft? {
    guard let raw = store.string(forKey: key),
          let data = raw.data(using: .utf8),
          let doc = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
          let title = doc["title"] as? String,
          let artist = doc["artist"] as? String,
          let lyrics = doc["lyrics"] as? String,
          let tagEntries = doc["tags"] as? [Any] else {
        return nil
    }
    return EditorDraft(
        title: title,
        artist: artist,
        tags: tagEntries.compactMap { $0 as? String },
        lyrics: lyrics
    )
}

/// Stores the draft as JSON; a failed encode is silently ignored, like the
/// web's try/catch around localStorage.
public func saveEditorDraft(_ key: String, _ draft: EditorDraft, in store: some EditorDraftStore) {
    guard let data = try? JSONEncoder().encode(draft),
          let text = String(data: data, encoding: .utf8) else {
        return
    }
    store.set(text, forKey: key)
}

public func clearEditorDraft(_ key: String, in store: some EditorDraftStore) {
    store.set(nil, forKey: key)
}

/// True when the editor state differs from the saved lyric: same comparison
/// as the web editor, against an empty lyric for a song not saved yet.
/// Tags compare element by element, order included.
public func isEditorDirty(_ draft: SongDraft, saved song: Song?) -> Bool {
    let savedTitle = song?.title ?? ""
    let savedArtist = song?.artist ?? ""
    let savedLyrics = song?.lyrics ?? ""
    let savedTags = song?.tags ?? []
    return draft.title != savedTitle
        || draft.artist != savedArtist
        || draft.lyrics != savedLyrics
        || !sameTags(draft.tags, savedTags)
}

private func sameTags(_ a: [String], _ b: [String]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { $0 == $1 }
}
