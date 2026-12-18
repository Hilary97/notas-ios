import Foundation

public enum DuplicateReason: String, Equatable, Sendable {
    case title
    case lyrics
    case similar
}

/// One library match for a candidate: the colliding song (its title feeds the
/// Spanish reason strings in the UI), why it collided and how strong the match is.
public struct DuplicateMatch: Equatable, Sendable {
    public let song: Song
    public let reason: DuplicateReason
    public let score: Double

    public init(song: Song, reason: DuplicateReason, score: Double) {
        self.song = song
        self.reason = reason
        self.score = score
    }
}

public struct DuplicateEntry: Sendable {
    public let song: Song
    public let title: String
    public let artist: String
    public let lyricsKey: String
    public let tokens: Set<String>
    public let titleTokens: Set<String>

    public init(song: Song, title: String, artist: String, lyricsKey: String, tokens: Set<String>, titleTokens: Set<String>) {
        self.song = song
        self.title = title
        self.artist = artist
        self.lyricsKey = lyricsKey
        self.tokens = tokens
        self.titleTokens = titleTokens
    }
}

/// Duplicate detection over the whole library, ported from the web importer.
/// Finds the library song a candidate would duplicate: same title and artist,
/// the same lyrics under another title, or nearly the same lyrics. The index
/// stays current as candidates are accepted, so duplicates inside one batch
/// are caught too.
public final class DuplicateIndex {
    /// A song shorter than this is never considered a lyric duplicate on its own.
    private static let minLyricsKey = 40
    /// Below this many lyric tokens the fuzzy comparison is too noisy to trust.
    private static let minTokens = 20
    private static let similarLyrics = 0.75
    private static let similarTitle = 0.75
    private static let similarTitleLyrics = 0.4
    /// Tokens present in this share of the library are useless for shortlisting.
    private static let commonTokenShare = 0.05
    private static let maxShortlist = 20
    /// Floor for the common-token cutoff on small libraries.
    private static let minCommonTokens = 20

    public private(set) var entries: [DuplicateEntry]
    public private(set) var byTitle: [String: [Int]]
    public private(set) var byLyrics: [String: [Int]]
    public private(set) var byToken: [String: [Int]]

    public init(songs: [Song] = []) {
        entries = []
        byTitle = [:]
        byLyrics = [:]
        byToken = [:]
        for song in songs { add(song) }
    }

    public func add(_ song: Song) {
        let title = normalize(song.title)
        let artist = normalize(song.artist)
        let lyricsKey = normalize(song.lyrics)
        let entry = DuplicateEntry(
            song: song,
            title: title,
            artist: artist,
            lyricsKey: lyricsKey,
            tokens: Set(tokenize(song.lyrics)),
            titleTokens: Set(tokenize(song.title))
        )
        let at = entries.count
        entries.append(entry)
        if !title.isEmpty { byTitle[title, default: []].append(at) }
        if lyricsKey.count >= Self.minLyricsKey { byLyrics[lyricsKey, default: []].append(at) }
        for token in entry.tokens { byToken[token, default: []].append(at) }
    }

    public func find(song candidate: Song) -> DuplicateMatch? {
        let title = normalize(candidate.title)
        let artist = normalize(candidate.artist)

        for at in byTitle[title] ?? [] {
            let entry = entries[at]
            if entry.artist == artist || entry.artist.isEmpty || artist.isEmpty {
                return DuplicateMatch(song: entry.song, reason: .title, score: 1)
            }
        }

        let lyricsKey = normalize(candidate.lyrics)
        if lyricsKey.count >= Self.minLyricsKey, let first = byLyrics[lyricsKey]?.first {
            return DuplicateMatch(song: entries[first].song, reason: .lyrics, score: 1)
        }

        let tokens = Set(tokenize(candidate.lyrics))
        if tokens.count < Self.minTokens { return nil }
        let titleTokens = Set(tokenize(candidate.title))

        var best: DuplicateMatch?
        for at in shortlist(tokens) {
            let entry = entries[at]
            let lyricsScore = Self.jaccard(tokens, entry.tokens)
            let titleScore = Self.jaccard(titleTokens, entry.titleTokens)
            let close = lyricsScore >= Self.similarLyrics
                || (titleScore >= Self.similarTitle && lyricsScore >= Self.similarTitleLyrics)
            if !close { continue }
            if best == nil || lyricsScore > best!.score {
                best = DuplicateMatch(song: entry.song, reason: .similar, score: lyricsScore)
            }
        }
        return best
    }

    /// Shortlists library songs that share unusual lyric words with the
    /// candidate. Common words ("de", "la", "amor" in a love-song library) are
    /// ignored, which keeps the comparison cheap on a large library.
    private func shortlist(_ tokens: Set<String>) -> [Int] {
        let common = max(Self.minCommonTokens, Int((Double(entries.count) * Self.commonTokenShare).rounded(.down)))
        var hits: [Int: Int] = [:]
        for token in tokens {
            guard let postings = byToken[token], postings.count <= common else { continue }
            for at in postings { hits[at, default: 0] += 1 }
        }
        return hits
            .sorted { lhs, rhs in lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value }
            .prefix(Self.maxShortlist)
            .map(\.key)
    }

    private static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        if a.isEmpty || b.isEmpty { return 0 }
        let shared = a.intersection(b).count
        if shared == 0 { return 0 }
        return Double(shared) / Double(a.count + b.count - shared)
    }
}
