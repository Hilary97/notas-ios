import Foundation

public struct MergeResult: Equatable, Sendable {
    public var added: Int
    public var updated: Int
    public var skipped: Int

    public init(added: Int = 0, updated: Int = 0, skipped: Int = 0) {
        self.added = added
        self.updated = updated
        self.skipped = skipped
    }
}

/// The lyric library, kept in one JSON file inside the app's own directory.
/// Every mutation rewrites the file atomically, so a crash mid-write leaves
/// the previous library intact.
public final class SongStore {
    private let fileURL: URL
    private var songs: [String: Song] = [:]

    public init(fileURL: URL) {
        self.fileURL = fileURL
        self.songs = Self.read(from: fileURL)
    }

    public convenience init(directory: URL) {
        self.init(fileURL: directory.appendingPathComponent("songs.json"))
    }

    private static func read(from url: URL) -> [String: Song] {
        guard let data = try? Data(contentsOf: url),
              let rows = try? JSONDecoder().decode([Song].self, from: data) else {
            return [:]
        }
        var map: [String: Song] = [:]
        for song in rows { map[song.id] = song }
        return map
    }

    private func persist() {
        // Newest first keeps the file readable and stable between writes.
        let rows = songs.values.sorted { lhs, rhs in
            lhs.updatedAt == rhs.updatedAt ? lhs.id < rhs.id : lhs.updatedAt > rhs.updatedAt
        }
        guard let data = try? JSONEncoder().encode(rows) else { return }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    public func list() -> [Song] {
        songs.values.sorted { lhs, rhs in
            lhs.updatedAt == rhs.updatedAt ? lhs.id < rhs.id : lhs.updatedAt > rhs.updatedAt
        }
    }

    public func get(_ id: String) -> Song? {
        songs[id]
    }

    public func put(_ song: Song) {
        songs[song.id] = song
        persist()
    }

    public func del(_ id: String) {
        songs.removeValue(forKey: id)
        persist()
    }

    public func bulkMerge(_ incoming: [Song]) -> MergeResult {
        var result = MergeResult()
        guard !incoming.isEmpty else { return result }
        for song in incoming {
            guard let current = songs[song.id] else {
                songs[song.id] = song
                result.added += 1
                continue
            }
            if song.updatedAt > current.updatedAt {
                // Keep the original creation time: the id identifies the same song.
                var kept = song
                kept.createdAt = current.createdAt
                songs[song.id] = kept
                result.updated += 1
            } else {
                result.skipped += 1
            }
        }
        persist()
        return result
    }

    public func bulkDelete(_ ids: [String]) -> Int {
        guard !ids.isEmpty else { return 0 }
        for id in ids { songs.removeValue(forKey: id) }
        persist()
        return ids.count
    }

    public func count() -> Int {
        songs.count
    }

    public func clear() {
        songs.removeAll()
        persist()
    }
}
