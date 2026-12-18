import Foundation

public let fieldWeights: [SearchField: Double] = [
    .title: 12, .artist: 8, .tags: 6, .body: 1,
]

/// Fields that take part in the inverted index, in weight order.
public enum SearchField: CaseIterable, Sendable {
    case title, artist, tags, body

    public var weight: Double { fieldWeights[self] ?? 0 }
}

/// The four normalized texts of one song, used for phrase matching.
struct SearchDoc: Sendable {
    var title: String
    var artist: String
    var tags: String
    var body: String
}

/// Which song ids contain a token, per field.
struct Postings: Sendable {
    var title: [String] = []
    var artist: [String] = []
    var tags: [String] = []
    var body: [String] = []

    subscript(field: SearchField) -> [String] {
        get {
            switch field {
            case .title: return title
            case .artist: return artist
            case .tags: return tags
            case .body: return body
            }
        }
        set {
            switch field {
            case .title: title = newValue
            case .artist: artist = newValue
            case .tags: tags = newValue
            case .body: body = newValue
            }
        }
    }
}

/// A title shorthand entry: "Corazón de Luna" -> "cdl", "cl", …
public struct InitialsEntry: Equatable, Sendable {
    public var text: String
    public var id: String
}

/// One search result.
public struct SearchHit: Equatable, Sendable {
    public var song: Song
    public var score: Double
    public var snippet: String
    /// Normalized terms that produced the hit, for highlighting.
    public var matched: [String]
}

/// In-memory inverted index. Built once per song set, so a keystroke costs a
/// handful of dictionary lookups instead of scanning every lyric.
public struct SearchIndex: Sendable {
    public let songs: [String: Song]
    /// Song ids newest first, the natural order for an empty query.
    public let order: [String]
    /// Every indexed token, sorted, so prefix scans are a binary search.
    let tokens: [String]
    let docs: [String: SearchDoc]
    let postings: [String: Postings]
    /// Title shorthands per song, sorted by text for prefix scans.
    let initials: [InitialsEntry]

    public init(songs: [Song]) {
        var byId: [String: Song] = [:]
        var docs: [String: SearchDoc] = [:]
        var postings: [String: Postings] = [:]

        func addField(_ id: String, _ field: SearchField, _ text: String) {
            for token in Set(tokenize(text)) {
                var entry = postings[token] ?? Postings()
                entry[field].append(id)
                postings[token] = entry
            }
        }

        for song in songs {
            let doc = SearchDoc(
                title: normalize(song.title),
                artist: normalize(song.artist),
                tags: normalize(song.tags.joined(separator: " ")),
                body: normalize(song.lyrics)
            )
            byId[song.id] = song
            docs[song.id] = doc
            addField(song.id, .title, song.title)
            addField(song.id, .artist, song.artist)
            addField(song.id, .tags, song.tags.joined(separator: " "))
            addField(song.id, .body, song.lyrics)
        }

        let order = songs
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                return lhs.title.compare(rhs.title, locale: .current) == .orderedAscending
            }
            .map(\.id)

        var initials: [InitialsEntry] = []
        for song in songs {
            for text in Self.acronymsOf(song.title) {
                initials.append(InitialsEntry(text: text, id: song.id))
            }
        }
        initials.sort { $0.text < $1.text }

        self.songs = byId
        self.order = order
        self.tokens = postings.keys.sorted()
        self.docs = docs
        self.postings = postings
        self.initials = initials
    }

    /// Words a shorthand usually skips: articles, prepositions and conjunctions,
    /// so "Corazón de Luna" answers both to "cdl" and to "cl".
    static let connectors: Set<String> = [
        "a", "al", "and", "con", "da", "das", "de", "del", "do", "dos", "e", "el", "en", "la",
        "las", "lo", "los", "mi", "o", "of", "para", "por", "que", "su", "the", "tu", "un",
        "una", "y",
    ]

    /// Every shorthand a title answers to: the initials of each run of words that
    /// starts inside the title, with and without connector words. Imported titles
    /// often carry numbering or extra words in front ("01 - Corazón de Luna",
    /// "Los Marcianos - Corazón de Luna"), and a title with a tail
    /// ("Corazón de Luna (en vivo)") keeps its shorthand too.
    static func acronymsOf(_ title: String) -> [String] {
        let words = tokenize(title)
        var out = Set<String>()
        if !words.isEmpty {
            for start in 0..<words.count {
                let run = Array(words[start...])
                add(run)
                add(run.filter { !connectors.contains($0) })
            }
        }

        func add(_ run: [String]) {
            let shorthand = run.map { $0.first.map(String.init) ?? "" }.joined()
            if shorthand.count >= Self.minInitialsQuery { out.insert(shorthand) }
        }

        return Array(out)
    }

    static let minInitialsQuery = 2
}

private let initialsWeight = SearchField.title.weight - 0.5
private let prefixFactor = 0.6
private let andBonus = 1.4
private let maxPrefixTokens = 500
private let snippetLength = 160

struct Term: Equatable, Sendable {
    var text: String
    /// While typing, the last word is incomplete unless the user typed a space.
    var prefix: Bool
}

enum QueryItem: Sendable {
    case term(Term)
    case phrase(String)
}

struct ParsedQuery: Sendable {
    var items: [QueryItem]
    var terms: [Term]
    var phrases: [String]
}

func parseQuery(_ query: String) -> ParsedQuery {
    var phrases: [String] = []
    var withoutPhrases = ""
    var i = query.startIndex
    while let quote = query[i...].firstIndex(of: "\"") {
        withoutPhrases += query[i..<quote]
        let after = query.index(after: quote)
        if let close = query[after...].firstIndex(of: "\"") {
            let inner = String(query[after..<close])
            let phrase = normalize(inner)
            if !phrase.isEmpty { phrases.append(phrase) }
            withoutPhrases += " "
            i = query.index(after: close)
        } else {
            // Unclosed quote stays in the query text, like the web regex leaves it.
            withoutPhrases += "\""
            i = after
        }
    }
    withoutPhrases += query[i...]

    let words = tokenize(withoutPhrases)
    let typingLastWord = !(withoutPhrases.last?.isWhitespace ?? false)
    let terms = words.enumerated().map { offset, text in
        Term(text: text, prefix: typingLastWord && offset == words.count - 1)
    }

    let items = terms.map(QueryItem.term) + phrases.map(QueryItem.phrase)
    return ParsedQuery(items: items, terms: terms, phrases: phrases)
}

/// First index in `sorted` whose element is not smaller than `target`.
private func lowerBound(_ sorted: [String], _ target: String) -> Int {
    var lo = 0
    var hi = sorted.count
    while lo < hi {
        let mid = (lo + hi) / 2
        if sorted[mid] < target { lo = mid + 1 } else { hi = mid }
    }
    return lo
}

private func prefixTokens(_ index: SearchIndex, _ prefix: String) -> [String] {
    var found: [String] = []
    var i = lowerBound(index.tokens, prefix)
    while i < index.tokens.count {
        let token = index.tokens[i]
        guard token.hasPrefix(prefix) else { break }
        found.append(token)
        if found.count >= maxPrefixTokens { break }
        i += 1
    }
    return found
}

typealias Scored = [String: Double]

private func termMatches(_ index: SearchIndex, _ term: Term) -> Scored {
    var out: Scored = [:]
    func consider(_ token: String, _ factor: Double) {
        guard let entry = index.postings[token] else { return }
        for field in SearchField.allCases {
            let weight = field.weight * factor
            for id in entry[field] {
                if weight > (out[id] ?? 0) { out[id] = weight }
            }
        }
    }

    consider(term.text, 1)
    if term.prefix {
        for token in prefixTokens(index, term.text) where token != term.text {
            consider(token, prefixFactor)
        }
    }
    return out
}

private func initialsMatches(_ index: SearchIndex, _ prefix: String) -> Scored {
    var out: Scored = [:]
    var lo = 0
    var hi = index.initials.count
    while lo < hi {
        let mid = (lo + hi) / 2
        if index.initials[mid].text < prefix { lo = mid + 1 } else { hi = mid }
    }
    var i = lo
    while i < index.initials.count {
        let entry = index.initials[i]
        guard entry.text.hasPrefix(prefix) else { break }
        out[entry.id] = initialsWeight
        i += 1
    }
    return out
}

/// Initials are title shorthand, so they only apply to a single word still
/// being typed: "cdl" finds "Corazón de Luna", while "cdl " does not.
private func initialsFor(_ index: SearchIndex, _ parsed: ParsedQuery) -> Scored {
    if !parsed.phrases.isEmpty || parsed.terms.count != 1 { return [:] }
    let term = parsed.terms[0]
    if !term.prefix || term.text.count < SearchIndex.minInitialsQuery { return [:] }
    return initialsMatches(index, term.text)
}

private func phraseMatches(_ index: SearchIndex, _ phrase: String) -> Scored {
    var out: Scored = [:]
    for (id, doc) in index.docs {
        var weight = 0.0
        if doc.title.contains(phrase) { weight = SearchField.title.weight + 3 }
        if doc.artist.contains(phrase) { weight = max(weight, SearchField.artist.weight + 2) }
        if doc.tags.contains(phrase) { weight = max(weight, SearchField.tags.weight + 2) }
        if doc.body.contains(phrase) { weight = max(weight, SearchField.body.weight + 1) }
        if weight > 0 { out[id] = weight }
    }
    return out
}

/// Keeps only the songs that match every item, summing their weights.
private func intersect(_ maps: [Scored]) -> Scored {
    guard let first = maps.first else { return [:] }
    var out: Scored = [:]
    for (id, weight) in first {
        var total = weight
        var inAll = true
        for map in maps.dropFirst() {
            guard let other = map[id] else {
                inAll = false
                break
            }
            total += other
        }
        if inAll { out[id] = total }
    }
    return out
}

private func union(_ maps: [Scored]) -> Scored {
    var out: Scored = [:]
    for map in maps {
        for (id, weight) in map {
            out[id] = (out[id] ?? 0) + weight
        }
    }
    return out
}

private func snippetFor(_ song: Song, _ terms: [String]) -> String {
    let lines = song.lyrics.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let asked = terms.filter { !$0.isEmpty }
    if !asked.isEmpty {
        for line in lines {
            let flat = normalize(line)
            if !flat.isEmpty && asked.contains(where: { flat.contains($0) }) {
                return truncate(line.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
    }
    let firstLine = lines.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    return truncate(firstLine?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
}

private func truncate(_ text: String) -> String {
    if text.count <= snippetLength { return text }
    let cut = String(text.prefix(snippetLength - 1)).trimmingCharacters(in: .whitespaces)
    return cut + "…"
}

/// Ranks songs for a query. Every word must match when possible (AND); if that
/// yields nothing the partial matches are returned instead, so a wrong extra
/// word never hides the song the user meant. The last word matches as a prefix
/// while typing. Quoted text matches as a contiguous phrase.
/// - Parameters:
///   - index: the index built once per song set.
///   - query: what the user typed.
///   - limit: maximum number of hits, 200 by default.
///   - tagFilter: when set, only songs carrying this exact tag survive.
public func search(
    _ index: SearchIndex,
    _ query: String,
    limit: Int = 200,
    tagFilter: String? = nil
) -> [SearchHit] {
    func withTagFilter(_ hits: [SearchHit]) -> [SearchHit] {
        guard let tagFilter else { return hits }
        return hits.filter { $0.song.tags.contains(tagFilter) }
    }

    let parsed = parseQuery(query)
    let matched = parsed.terms.map(\.text) + parsed.phrases

    if parsed.items.isEmpty {
        let hits = index.order.prefix(limit).compactMap { id -> SearchHit? in
            guard let song = index.songs[id] else { return nil }
            return SearchHit(song: song, score: 0, snippet: snippetFor(song, []), matched: [])
        }
        return withTagFilter(hits)
    }

    let exactMaps = parsed.items.map { item -> Scored in
        switch item {
        case .phrase(let phrase): return phraseMatches(index, phrase)
        case .term(let term): return termMatches(index, Term(text: term.text, prefix: false))
        }
    }
    let relaxedMaps = parsed.items.map { item -> Scored in
        switch item {
        case .phrase(let phrase): return phraseMatches(index, phrase)
        case .term(let term): return termMatches(index, term)
        }
    }
    let initials = initialsFor(index, parsed)
    if relaxedMaps.allSatisfy({ $0.isEmpty }) && initials.isEmpty { return [] }

    // Three tiers, most precise first: every word exact, then the word being
    // typed may still be a prefix, and finally partial matches so a wrong extra
    // word never hides the song the user meant. Initials are added on top.
    let exact = intersect(exactMaps)
    let relaxed = exact.isEmpty ? intersect(relaxedMaps) : exact
    let scored = relaxed.isEmpty ? union(relaxedMaps) : relaxed
    let bonus = relaxed.isEmpty ? 1.0 : andBonus

    var ranked: [String: Double] = [:]
    for (id, score) in scored { ranked[id] = score * bonus }
    for (id, weight) in initials { ranked[id] = (ranked[id] ?? 0) + weight }

    let hits = ranked
        .compactMap { entry -> (id: String, score: Double)? in
            guard index.songs[entry.key] != nil else { return nil }
            return (entry.key, entry.value)
        }
        .sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            let songA = index.songs[lhs.id] ?? Song(id: "", title: "", artist: "", lyrics: "", tags: [], createdAt: 0, updatedAt: 0)
            let songB = index.songs[rhs.id] ?? Song(id: "", title: "", artist: "", lyrics: "", tags: [], createdAt: 0, updatedAt: 0)
            if songA.updatedAt != songB.updatedAt { return songA.updatedAt > songB.updatedAt }
            return songA.title.compare(songB.title, locale: .current) == .orderedAscending
        }
        .prefix(limit)
        .compactMap { id, score -> SearchHit? in
            guard let song = index.songs[id] else { return nil }
            return SearchHit(song: song, score: score, snippet: snippetFor(song, matched), matched: matched)
        }
    return withTagFilter(hits)
}
