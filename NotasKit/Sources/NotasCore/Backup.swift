import Foundation

/// Parity with the web backup format (`src/lib/backup.ts`): one pretty-printed
/// JSON document holding every song, restorable with merge-by-id semantics.
public let backupApp = "letras"
public let backupVersion = 1

public struct BackupParseResult: Equatable, Sendable {
    public var songs: [Song]
    public var skipped: Int

    public init(songs: [Song], skipped: Int) {
        self.songs = songs
        self.skipped = skipped
    }
}

public enum BackupError: Error, Equatable {
    case notJSON
    case notEnvelope
}

extension BackupError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notJSON:
            return "invalid backup: the file is not valid JSON"
        case .notEnvelope:
            return "invalid backup: expected an object with a \"songs\" array"
        }
    }
}

/// Serializes the library the way `serializeBackup` does on the web: an
/// envelope with the app name, format version and export timestamp, followed
/// by every song, pretty-printed so the file stays readable.
public func serializeBackup(songs: [Song], exportedAt: Double = Date().timeIntervalSince1970 * 1000) -> String {
    let envelope: [String: Any] = [
        "app": backupApp,
        "version": backupVersion,
        "exportedAt": exportedAt,
        "songs": songs.map { song -> [String: Any] in
            [
                "id": song.id,
                "title": song.title,
                "artist": song.artist,
                "lyrics": song.lyrics,
                "tags": song.tags,
                "createdAt": song.createdAt,
                "updatedAt": song.updatedAt,
            ]
        },
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted, .sortedKeys]),
          let text = String(data: data, encoding: .utf8) else {
        return "{}"
    }
    return text
}

/**
 * Reads a backup document written by `serializeBackup`. Malformed songs are
 * dropped and counted instead of failing the whole restore.
 */
public func parseBackup(_ data: Data) throws -> BackupParseResult {
    let doc: Any
    do {
        doc = try JSONSerialization.jsonObject(with: data, options: [])
    } catch {
        throw BackupError.notJSON
    }
    guard let object = doc as? [String: Any], let entries = object["songs"] as? [Any] else {
        throw BackupError.notEnvelope
    }

    var songs: [Song] = []
    var skipped = 0
    for entry in entries {
        if let song = backupSong(from: entry) {
            songs.append(song)
        } else {
            skipped += 1
        }
    }
    return BackupParseResult(songs: songs, skipped: skipped)
}

public func parseBackup(_ text: String) throws -> BackupParseResult {
    try parseBackup(Data(text.utf8))
}

/// `letras-YYYY-MM-DD.json`, in the local calendar, like the web export.
public func backupFileName(now: Date = Date()) -> String {
    let parts = Calendar.current.dateComponents([.year, .month, .day], from: now)
    return String(
        format: "letras-%04d-%02d-%02d.json",
        parts.year ?? 0,
        parts.month ?? 0,
        parts.day ?? 0
    )
}

private func backupText(_ value: Any?) -> String {
    guard let text = value as? String else { return "" }
    return text
        .replacingOccurrences(of: "\r\n", with: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func backupTime(_ value: Any?) -> Double {
    guard let number = value as? NSNumber else { return 0 }
    // JSON `true` also bridges to NSNumber; only real numbers count.
    if CFGetTypeID(number) == CFBooleanGetTypeID() { return 0 }
    let time = number.doubleValue
    return time.isFinite ? time : 0
}

private func backupTags(_ value: Any?) -> [String] {
    guard let entries = value as? [Any] else { return [] }
    return entries
        .compactMap { $0 as? String }
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
}

private func backupSong(from value: Any?) -> Song? {
    guard let raw = value as? [String: Any] else { return nil }
    let id = backupText(raw["id"])
    let title = backupText(raw["title"])
    guard !id.isEmpty, !title.isEmpty else { return nil }
    let createdAt = backupTime(raw["createdAt"])
    let updatedAt = backupTime(raw["updatedAt"])
    return Song(
        id: id,
        title: title,
        artist: backupText(raw["artist"]),
        lyrics: backupText(raw["lyrics"]),
        tags: backupTags(raw["tags"]),
        createdAt: createdAt,
        updatedAt: updatedAt == 0 ? createdAt : updatedAt
    )
}
