import Foundation

/// A song produced by an importer, before it gets an id or timestamps.
/// (The web counterpart lives in `importHtml.ts`; the HTML strategies in T9
/// reuse this type.)
public struct ImportedSong: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var lyrics: String

    public init(title: String, artist: String, lyrics: String) {
        self.title = title
        self.artist = artist
        self.lyrics = lyrics
    }
}

private let titleSeparators = [" – ", " — ", " - ", " | ", " por "]
private let untitledTitles: Set<String> = ["untitled", "sin titulo", "sin nombre"]

private func decodeTitle(_ raw: String) -> String {
    raw
        .replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&quot;", with: "\"")
        .replacingOccurrences(of: "&#39;", with: "'")
        .replacingOccurrences(of: "&apos;", with: "'")
        .replacingOccurrences(of: "&nbsp;", with: " ")
        .replacingOccurrences(of: "&amp;", with: "&")
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func firstLine(of lyrics: String) -> String {
    for line in lyrics.components(separatedBy: "\n") {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return String(trimmed.prefix(60))
        }
    }
    return ""
}

private func firstCDATA(in xml: String) -> String? {
    guard let start = xml.range(of: "<![CDATA["),
          let end = xml[start.upperBound...].range(of: "]]>")
    else { return nil }
    let content = String(xml[start.upperBound..<end.lowerBound])
    return content.isEmpty ? nil : content
}

private func firstTagContent(in xml: String, tag: String) -> String {
    guard let start = xml.range(of: "<\(tag)>"),
          let end = xml[start.upperBound...].range(of: "</\(tag)>")
    else { return "" }
    return String(xml[start.upperBound..<end.lowerBound])
}

/// "Title - Artist" on the first recognized separator (en dash, em dash, hyphen,
/// pipe or " por "); otherwise the whole text is the title.
public func splitTitleArtist(_ raw: String) -> (title: String, artist: String) {
    let title = collapseWhitespace(raw)
    for separator in titleSeparators {
        if let range = title.range(of: separator), range.lowerBound > title.startIndex {
            let left = title[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            let right = title[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !right.isEmpty {
                return (left, right)
            }
        }
    }
    return (title, "")
}

/// Reads a Znote `Note.znel` document: the title lives in `<ZTitle>` and the
/// note body is HTML inside the first CDATA block.
public func parseZnel(_ xml: String) -> ImportedSong? {
    guard let cdata = firstCDATA(in: xml) else { return nil }
    let lyrics = htmlToLyrics(cdata)
    if lyrics.isEmpty { return nil }

    let rawTitle = firstTagContent(in: xml, tag: "ZTitle")
    let (splitTitle, splitArtist) = splitTitleArtist(decodeTitle(rawTitle))
    var title = splitTitle
    let artist = splitArtist
    if title.isEmpty || untitledTitles.contains(title.lowercased()) {
        let fallback = firstLine(of: lyrics)
        if fallback.isEmpty { return nil }
        title = fallback
    }
    return ImportedSong(title: title, artist: artist, lyrics: lyrics)
}

/// Reads a `.znote` export file (a tar with a `Note.znel` inside): the first
/// entry named `Note.znel` case-insensitively wins, otherwise any `.znel`.
public func parseZnote(_ data: Data) -> ImportedSong? {
    let entries = readTar(data)
    let note = entries.first { $0.name.lowercased().hasSuffix("note.znel") }
        ?? entries.first { $0.name.lowercased().hasSuffix(".znel") }
    guard let note else { return nil }
    return parseZnel(String(decoding: note.data, as: UTF8.self))
}
