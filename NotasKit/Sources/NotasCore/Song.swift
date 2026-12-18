import Foundation

/// One saved lyric. Timestamps are milliseconds since the epoch, matching the
/// JSON backup files the web app already produces.
public struct Song: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var artist: String
    public var lyrics: String
    public var tags: [String]
    public var createdAt: Double
    public var updatedAt: Double

    public init(id: String, title: String, artist: String, lyrics: String, tags: [String], createdAt: Double, updatedAt: Double) {
        self.id = id
        self.title = title
        self.artist = artist
        self.lyrics = lyrics
        self.tags = tags
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// What the editor holds before a song is saved: no timestamps yet.
public struct SongDraft: Equatable, Sendable {
    public var id: String?
    public var title: String
    public var artist: String
    public var lyrics: String
    public var tags: [String]

    public init(id: String? = nil, title: String = "", artist: String = "", lyrics: String = "", tags: [String] = []) {
        self.id = id
        self.title = title
        self.artist = artist
        self.lyrics = lyrics
        self.tags = tags
    }
}

public func newId(now: Double = Date().timeIntervalSince1970 * 1000) -> String {
    // The web app mints UUIDs; UUID strings satisfy the same contract.
    UUID().uuidString.lowercased()
}

/// Trims the fields the same way the web editor does: title and artist
/// trimmed, CRLF collapsed to LF in the lyrics, blank tags dropped.
public func emptySong(_ draft: SongDraft, now: Double = Date().timeIntervalSince1970 * 1000) -> Song {
    Song(
        id: draft.id ?? newId(now: now),
        title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
        artist: draft.artist.trimmingCharacters(in: .whitespacesAndNewlines),
        lyrics: draft.lyrics.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
        tags: draft.tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
        createdAt: now,
        updatedAt: now
    )
}
