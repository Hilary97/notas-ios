import Foundation

/// One result of reading a hand-made lyrics page: the songs found and the
/// strategy name that produced them, for the import preview line.
public struct ParsedHtml: Equatable, Sendable {
    public var songs: [ImportedSong]
    public var strategy: String

    public init(songs: [ImportedSong], strategy: String) {
        self.songs = songs
        self.strategy = strategy
    }
}

/// Containers the import tries first, in order; the first selector with
/// matches wins. Only outermost matches count (nested ones are already
/// covered by their parent container).
let containerSelectors = [
    "[data-song]",
    ".song",
    ".songs .song-card",
    ".cancion",
    ".song-card",
    ".lyric-card",
    ".lyrics",
    ".letra",
]

let titleSelectors = "h1,h2,h3,h4,h5,h6,.title,.song-title,[class*=\"title\"],[class*=\"titulo\"]"
let artistSelectors = ".artist,.author,.song-artist,[class*=\"artist\"],[class*=\"autor\"],[class*=\"interprete\"]"
let lyricsSelectors = "pre,.lyrics-text,.song-lyrics,.letra-texto,[class*=\"lyric\"],[class*=\"letra\"]"

// MARK: - Selector helpers

/// All descendant elements matching any alternative of `selector`, in
/// document order (the DOM `querySelectorAll` order, which the tolerant
/// parser's per-alternative grouping does not give for mixed selectors like
/// `h1,h2,h3,h4,h5,h6`).
private func allDescendants(_ root: HtmlNode, matching selector: String) -> [HtmlNode] {
    var out: [HtmlNode] = []
    func walk(_ node: HtmlNode) {
        for child in node.children where child.isElement {
            if child.matches(selector) { out.append(child) }
            walk(child)
        }
    }
    walk(root)
    return out
}

/// First descendant element matching `selector` in document order, or nil.
private func firstDescendant(_ root: HtmlNode, matching selector: String) -> HtmlNode? {
    for child in root.children where child.isElement {
        if child.matches(selector) { return child }
        if let found = firstDescendant(child, matching: selector) { return found }
    }
    return nil
}

extension HtmlNode {
    /// Next element sibling, or nil.
    var nextElementSibling: HtmlNode? {
        guard let parent, let index = parent.children.firstIndex(where: { $0 === self }) else { return nil }
        return parent.children[(index + 1)...].first { $0.isElement }
    }

    /// Previous element sibling, or nil.
    var previousElementSibling: HtmlNode? {
        guard let parent, let index = parent.children.firstIndex(where: { $0 === self }) else { return nil }
        return parent.children[..<index].last { $0.isElement }
    }
}

/// Deep copy of a subtree, so title/artist nodes can be dropped from a
/// container without touching the document the other strategies still read.
private func cloneNode(_ node: HtmlNode) -> HtmlNode {
    let copy: HtmlNode
    switch node.kind {
    case .element(let name, let attributes):
        copy = HtmlNode(kind: .element(name: name, attributes: attributes))
    case .text(let text):
        copy = HtmlNode(kind: .text(text))
    case .comment(let comment):
        copy = HtmlNode(kind: .comment(comment))
    case .cdata(let cdata):
        copy = HtmlNode(kind: .cdata(cdata))
    }
    for child in node.children {
        copy.append(cloneNode(child))
    }
    return copy
}

// MARK: - Text helpers

private func textOf(_ node: HtmlNode?) -> String {
    node.map { collapseWhitespace($0.textContent) } ?? ""
}

/// The document `<title>` text, collapsed, like the DOM `document.title`.
private func documentTitle(_ doc: HtmlNode) -> String {
    collapseWhitespace(doc.querySelector("title")?.textContent ?? "")
}

private func headingLevel(_ node: HtmlNode) -> Int {
    guard let tag = node.tagName, tag.count == 2, tag.hasPrefix("H"),
          let level = Int(String(tag.dropFirst())), (1...6).contains(level)
    else { return 0 }
    return level
}

// MARK: - Strategies

private func isOutermost(_ node: HtmlNode, selector: String) -> Bool {
    var cursor = node.parent
    while let ancestor = cursor {
        if ancestor.isElement && ancestor.matches(selector) { return false }
        cursor = ancestor.parent
    }
    return true
}

private func fromContainers(_ doc: HtmlNode) -> [ImportedSong] {
    for selector in containerSelectors {
        let containers = allDescendants(doc, matching: selector).filter { isOutermost($0, selector: selector) }
        if containers.isEmpty { continue }

        var songs: [ImportedSong] = []
        for container in containers {
            let titleNode = firstDescendant(container, matching: titleSelectors)
            let artistNode = firstDescendant(container, matching: artistSelectors)
            let titleText = textOf(titleNode)
            let rawTitle = !titleText.isEmpty ? titleText : (container.attributes["data-title"] ?? "")
            let (splitTitle, titleArtist) = splitTitleArtist(rawTitle)
            let artistText = textOf(artistNode)
            let artist = !artistText.isEmpty ? artistText : (container.attributes["data-artist"] ?? titleArtist)

            let lyricsNode = firstDescendant(container, matching: lyricsSelectors)
            let lyrics: String
            if let lyricsNode, lyricsNode !== titleNode, lyricsNode !== artistNode {
                lyrics = extractLines(lyricsNode)
            } else {
                let clone = cloneNode(container)
                clone.removeSubtrees(titleSelectors)
                clone.removeSubtrees(artistSelectors)
                lyrics = extractLines(clone)
            }

            if !splitTitle.isEmpty {
                songs.append(ImportedSong(title: splitTitle, artist: artist, lyrics: lyrics))
            }
        }
        if !songs.isEmpty { return songs }
    }
    return []
}

private func fromHeadings(_ doc: HtmlNode) -> [ImportedSong] {
    var songs: [ImportedSong] = []
    for heading in allDescendants(doc, matching: "h1,h2,h3,h4,h5,h6") {
        let level = headingLevel(heading)
        var blocks: [String] = []
        var sibling = heading.nextElementSibling
        while let node = sibling {
            let nextLevel = headingLevel(node)
            if nextLevel > 0 && nextLevel <= level { break }
            let text = extractLines(node)
            if !text.isEmpty { blocks.append(text) }
            sibling = node.nextElementSibling
        }
        let (title, artist) = splitTitleArtist(textOf(heading))
        if !title.isEmpty {
            songs.append(ImportedSong(
                title: title,
                artist: artist,
                lyrics: blocks.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
    }
    return songs
}

private func fromPreBlocks(_ doc: HtmlNode) -> [ImportedSong] {
    var songs: [ImportedSong] = []
    let pageTitle = documentTitle(doc)
    for pre in allDescendants(doc, matching: "pre") {
        var heading = pre.previousElementSibling
        while let node = heading, headingLevel(node) == 0 {
            heading = node.previousElementSibling
        }
        let headingText = textOf(heading)
        let (title, artist) = splitTitleArtist(!headingText.isEmpty ? headingText : pageTitle)
        let lyrics = extractLines(pre)
        if !title.isEmpty && !lyrics.isEmpty {
            songs.append(ImportedSong(title: title, artist: artist, lyrics: lyrics))
        }
    }
    return songs
}

private func fromSinglePage(_ doc: HtmlNode) -> [ImportedSong] {
    let heading = firstDescendant(doc, matching: "h1") ?? firstDescendant(doc, matching: "h2")
    let headingText = textOf(heading)
    let (title, artist) = splitTitleArtist(!headingText.isEmpty ? headingText : documentTitle(doc))
    guard !title.isEmpty else { return [] }

    var root = firstDescendant(doc, matching: "main,article,[role=\"main\"]") ?? doc.querySelector("body")
    if root == nil {
        // No real document wrapper (a fragment): the tolerant parser has no
        // synthetic body, so read the whole tree minus head-only metadata.
        doc.removeSubtrees("head,title,meta,link,base")
        root = doc
    }
    let lyrics = extractLines(root!)
    guard !lyrics.isEmpty else { return [] }
    return [ImportedSong(title: title, artist: artist, lyrics: lyrics)]
}

// MARK: - Dedupe and entry point

private func dedupeSongs(_ songs: [ImportedSong]) -> [ImportedSong] {
    var seen: Set<String> = []
    var out: [ImportedSong] = []
    for song in songs {
        let key = "\(normalize(song.title))|\(normalize(song.artist))|\(String(normalize(song.lyrics).prefix(200)))"
        if seen.insert(key).inserted { out.append(song) }
    }
    return out
}

/**
 * Best-effort reader for a hand-made lyrics page: tries song containers, then
 * headings, then `<pre>` blocks, then a single titled page. The import UI
 * shows the result before anything is stored.
 */
public func parseSongHtml(_ html: String) -> ParsedHtml {
    let doc = parseHtml(html)
    doc.removeSubtrees("script,style,noscript,template,svg")

    let attempts: [(String, () -> [ImportedSong])] = [
        ("contenedores de canción", { fromContainers(doc) }),
        ("títulos con su letra debajo", { fromHeadings(doc) }),
        ("bloques de texto", { fromPreBlocks(doc) }),
        ("página de una sola letra", { fromSinglePage(doc) }),
    ]

    for (strategy, run) in attempts {
        let candidates = run().filter { song in
            !song.title.isEmpty && !song.lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let songs = dedupeSongs(candidates)
        if !songs.isEmpty { return ParsedHtml(songs: songs, strategy: strategy) }
    }
    return ParsedHtml(songs: [], strategy: "sin coincidencias")
}
