import Foundation

/// One picked file: its name, bytes and — when the user picked a folder — the
/// path inside that folder (`webkitRelativePath` on the web), used to tag
/// lyrics with their notebook.
public struct ImportFile: Sendable {
    public let name: String
    public let data: Data
    public let relativePath: String

    public init(name: String, data: Data, relativePath: String = "") {
        self.name = name
        self.data = data
        self.relativePath = relativePath
    }
}

/// What one file turned out to be.
public enum FileImport: Equatable, Sendable {
    case lyrics(songs: [ImportedSong], note: String)
    case backup(songs: [Song], note: String)
}

/// A lyric from the batch, with the notebook tag detected for its folder (if
/// any); the dialog applies the manual tag only to lyrics without one.
public struct TaggedLyrics: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var lyrics: String
    public var tag: String?

    public init(title: String, artist: String, lyrics: String, tag: String? = nil) {
        self.title = title
        self.artist = artist
        self.lyrics = lyrics
        self.tag = tag
    }

    public init(song: ImportedSong, tag: String? = nil) {
        self.init(title: song.title, artist: song.artist, lyrics: song.lyrics, tag: tag)
    }
}

/// The batch the import dialog previews: candidates, notebook names, detected
/// strategies for the review line and per-file failures.
public struct BatchImport: Equatable, Sendable {
    public var lyrics: [TaggedLyrics]
    public var backups: [Song]
    public var notebooks: [String]
    public var notes: [String]
    public var problems: [String]

    public init(
        lyrics: [TaggedLyrics] = [],
        backups: [Song] = [],
        notebooks: [String] = [],
        notes: [String] = [],
        problems: [String] = []
    ) {
        self.lyrics = lyrics
        self.backups = backups
        self.notebooks = notebooks
        self.notes = notes
        self.problems = problems
    }
}

/// Import failure with the exact message the web import shows per file.
public struct ImportError: Error, LocalizedError, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

/// The message the batch collects for a failed file.
private func errorMessage(of error: Error) -> String {
    if let importError = error as? ImportError { return importError.message }
    if let localized = error as? LocalizedError, let description = localized.errorDescription { return description }
    return String(describing: error)
}

private func hasExtension(_ name: String, _ extensions: [String]) -> Bool {
    extensions.contains { name.lowercased().hasSuffix($0) }
}

/// Folder segments of a picked file, from the directory input's relative path
/// (or just the name when the file was picked on its own).
private func folderSegments(of file: ImportFile) -> [String] {
    let path = file.relativePath.isEmpty ? file.name : file.relativePath
    var segments = path.components(separatedBy: "/").filter { !$0.isEmpty }
    if !segments.isEmpty { segments.removeLast() } // the file name itself
    return segments
}

/**
 * Reads one file the user picked: a Znote export, an HTML lyrics page or a
 * JSON backup. Anything else is treated as HTML so pasted/text exports work.
 */
public func readImportFile(_ file: ImportFile) throws -> FileImport {
    if hasExtension(file.name, [".znote", ".znel"]) {
        guard let song = parseZnote(file.data) else {
            throw ImportError("\(file.name): el cuaderno no tiene una letra legible")
        }
        return .lyrics(songs: [song], note: "cuaderno Znote")
    }

    if hasExtension(file.name, [".json"]) {
        let parsed = try parseBackup(String(decoding: file.data, as: UTF8.self))
        guard !parsed.songs.isEmpty else {
            throw ImportError("\(file.name): el backup no tiene letras legibles")
        }
        return .backup(songs: parsed.songs, note: "backup JSON")
    }

    let text = String(decoding: file.data, as: UTF8.self)
    if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
        let parsed = try parseBackup(text)
        guard !parsed.songs.isEmpty else {
            throw ImportError("\(file.name): el backup no tiene letras legibles")
        }
        return .backup(songs: parsed.songs, note: "backup JSON")
    }

    let parsed = parseSongHtml(text)
    guard !parsed.songs.isEmpty else {
        throw ImportError("\(file.name): no encontré letras en ese HTML")
    }
    return .lyrics(songs: parsed.songs, note: parsed.strategy)
}

// MARK: - Notebooks

private struct Notebook {
    let folder: String
    let name: String
}

/// A notebook folder is identified by its `meta.json`, which carries the name
/// and must live in a parent folder.
private func notebookFrom(_ file: ImportFile) -> Notebook? {
    guard hasExtension(file.name, [".json"]) else { return nil }
    guard let object = (try? JSONSerialization.jsonObject(with: file.data)) as? [String: Any],
          (object["data_type"] as? String) == "NOTEBOOK"
    else { return nil }
    let name = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let segments = folderSegments(of: file)
    guard !name.isEmpty, let folder = segments.last else { return nil }
    return Notebook(folder: folder, name: name)
}

/// Tag for a lyric whose folder segments match a notebook; the longest
/// matching folder wins.
private func notebookTag(_ notebooks: [Notebook], _ segments: [String]) -> String? {
    var best: Notebook?
    for notebook in notebooks where segments.contains(notebook.folder) {
        if best == nil || notebook.folder.count > best!.folder.count { best = notebook }
    }
    return best?.name
}

/**
 * Reads a whole selection at once. Notebook `meta.json` files are used to tag
 * each lyric with the notebook it came from ("Misa", "Mis Melodias"), even
 * when the user picks the parent folder of every notebook.
 */
public func readImportFiles(_ files: [ImportFile]) -> BatchImport {
    var result = BatchImport()
    var notebooks: [Notebook] = []
    var rest: [ImportFile] = []

    for file in files {
        if let notebook = notebookFrom(file) {
            notebooks.append(notebook)
            if !result.notebooks.contains(notebook.name) { result.notebooks.append(notebook.name) }
            continue
        }
        rest.append(file)
    }

    for file in rest {
        do {
            let single = try readImportFile(file)
            switch single {
            case .lyrics(let songs, let note):
                if !result.notes.contains(note) { result.notes.append(note) }
                let tag = notebookTag(notebooks, folderSegments(of: file))
                result.lyrics.append(contentsOf: songs.map { TaggedLyrics(song: $0, tag: tag) })
            case .backup(let songs, let note):
                if !result.notes.contains(note) { result.notes.append(note) }
                result.backups.append(contentsOf: songs)
            }
        } catch {
            result.problems.append(errorMessage(of: error))
        }
    }

    return result
}
