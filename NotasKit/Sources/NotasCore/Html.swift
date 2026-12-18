import Foundation

// MARK: - Node tree

/// A node of the tolerant HTML tree: an element, text, a comment or a CDATA
/// section. Elements keep uppercase tag names and lowercased attribute names,
/// like the DOM. This is the public API the import strategies (song containers,
/// headings, `<pre>` blocks) build on.
public final class HtmlNode {
    public enum Kind: Equatable {
        /// An element; `name` is the uppercase tag name.
        case element(name: String, attributes: [String: String])
        /// Decoded text.
        case text(String)
        /// An HTML comment (also used for CDATA sections, which the HTML DOM
        /// treats as comments and never counts as text).
        case comment(String)
        case cdata(String)
    }

    public let kind: Kind
    public internal(set) var children: [HtmlNode] = []
    public internal(set) weak var parent: HtmlNode?

    init(kind: Kind) {
        self.kind = kind
    }

    public var isElement: Bool {
        if case .element = kind { return true }
        return false
    }

    /// Uppercase tag name, or nil for non-elements. The document root is the
    /// synthetic element `#document`.
    public var tagName: String? {
        if case .element(let name, _) = kind { return name }
        return nil
    }

    public var attributes: [String: String] {
        if case .element(_, let attributes) = kind { return attributes }
        return [:]
    }

    /// Whitespace-separated `class` tokens.
    public var classes: [String] {
        (attributes["class"] ?? "").split { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\u{0C}" }.map(String.init)
    }

    /// Concatenated descendant text. Comments and CDATA sections contribute
    /// nothing (HTML DOM behavior).
    public var textContent: String {
        switch kind {
        case .text(let text):
            return text
        case .element, .comment, .cdata:
            return children.map(\.textContent).joined()
        }
    }

    func append(_ child: HtmlNode) {
        children.append(child)
        child.parent = self
    }

    /// Detaches this node from its parent.
    public func removeFromParent() {
        parent?.children.removeAll { $0 === self }
        parent = nil
    }

    /// Removes every descendant element matching the selector, in document
    /// order, together with its subtree. Returns whether anything was removed.
    @discardableResult
    public func removeSubtrees(_ selector: String) -> Bool {
        var removed = false
        for child in children {
            if child.isElement && child.matches(selector) {
                child.removeFromParent()
                removed = true
            } else {
                removed = child.removeSubtrees(selector) || removed
            }
        }
        return removed
    }

    /// All descendant elements matching any comma-separated selector, in
    /// document order, without duplicates. Does not include `self`.
    public func querySelectorAll(_ selector: String) -> [HtmlNode] {
        var out: [HtmlNode] = []
        for alternative in selector.split(separator: ",") {
            let parts = alternative.split { $0 == " " || $0 == "\t" || $0 == "\n" }.map(String.init)
            guard !parts.isEmpty else { continue }
            collectMatches(parts, into: &out)
        }
        return out
    }

    /// First matching descendant, or nil.
    public func querySelector(_ selector: String) -> HtmlNode? {
        querySelectorAll(selector).first
    }

    /// Whether this element matches one of the comma-separated alternatives.
    public func matches(_ selector: String) -> Bool {
        selector.split(separator: ",").contains { alternative in
            let parts = alternative.split { $0 == " " || $0 == "\t" || $0 == "\n" }.map(String.init)
            return !parts.isEmpty && matchesCompound(parts)
        }
    }

    /// `parts` is one compound selector chain split on descendant combinators,
    /// e.g. `[".songs", ".song-card"]`. The element must match the last part
    /// and have ancestors matching the earlier parts in order.
    func matchesCompound(_ parts: [String]) -> Bool {
        guard let last = parts.last, matchesSimple(last) else { return false }
        var cursor = parent
        for index in stride(from: parts.count - 2, through: 0, by: -1) {
            var found: HtmlNode?
            while let ancestor = cursor {
                if ancestor.isElement && ancestor.matchesSimple(parts[index]) {
                    found = ancestor
                    break
                }
                cursor = ancestor.parent
            }
            guard found != nil else { return false }
            cursor = found?.parent
        }
        return true
    }

    /// One simple selector: optional tag name (`*` matches anything), `.class`
    /// parts, and attribute tests `[attr]`, `[attr="v"]`, `[attr='v']`,
    /// `[attr=v]`, `[attr*="v"]`. Attribute names are case-insensitive.
    func matchesSimple(_ selector: String) -> Bool {
        var index = selector.startIndex
        var tag: String?
        if selector.first == "*" {
            index = selector.index(after: index)
        } else {
            let start = index
            while index < selector.endIndex,
                  selector[index].isLetter || selector[index].isNumber || selector[index] == "-" || selector[index] == "_" {
                index = selector.index(after: index)
            }
            if index > start { tag = String(selector[start..<index]).uppercased() }
        }
        if let tag, tag != tagName { return false }

        while index < selector.endIndex {
            let char = selector[index]
            if char == "." {
                index = selector.index(after: index)
                let start = index
                while index < selector.endIndex && selector[index] != "." && selector[index] != "[" {
                    index = selector.index(after: index)
                }
                guard !classes.contains(String(selector[start..<index])) else { continue }
                return false
            }
            if char == "[" {
                guard let close = selector[index...].firstIndex(of: "]") else { return false }
                let inner = String(selector[selector.index(after: index)..<close])
                index = selector.index(after: close)
                // name, optional operator ("=" or "*"), optional quoted value
                let nameStart = inner.startIndex
                var nameEnd = nameStart
                while nameEnd < inner.endIndex && inner[nameEnd] != "=" && inner[nameEnd] != "*" {
                    nameEnd = inner.index(after: nameEnd)
                }
                let name = String(inner[nameStart..<nameEnd]).lowercased()
                if nameEnd == inner.endIndex {
                    if attributes[name] == nil { return false }
                    continue
                }
                var operatorIndex = nameEnd
                var substring = false
                if inner[operatorIndex] == "*" {
                    substring = true
                    operatorIndex = inner.index(after: operatorIndex)
                }
                guard operatorIndex < inner.endIndex, inner[operatorIndex] == "=" else { return false }
                var value = String(inner[inner.index(after: operatorIndex)...])
                if value.count >= 2, value.hasPrefix("\"") || value.hasPrefix("'") {
                    value = String(value.dropFirst().dropLast())
                }
                guard let actual = attributes[name] else { return false }
                if substring ? !actual.contains(value) : actual != value { return false }
                continue
            }
            return false
        }
        return true
    }

    private func collectMatches(_ parts: [String], into out: inout [HtmlNode]) {
        for child in children {
            if child.isElement && child.matchesCompound(parts) {
                out.append(child)
            }
            child.collectMatches(parts, into: &out)
        }
    }
}

// MARK: - Tokenizer / tree builder

private let voidElements: Set<String> = [
    "AREA", "BASE", "BR", "COL", "EMBED", "HR", "IMG", "INPUT", "LINK", "META", "PARAM", "SOURCE", "TRACK", "WBR",
]

/// Subtrees the import pipeline never wants: their markup/text is dropped
/// while parsing, like the web import removing them before reading lyrics.
private let droppedSubtrees: Set<String> = ["SCRIPT", "STYLE", "NOSCRIPT", "TEMPLATE", "SVG"]

/// Start tags that implicitly close an open `<p>`.
private let paragraphClosers: Set<String> = [
    "P", "DIV", "UL", "OL", "LI", "TABLE", "TR", "TD", "TH", "BLOCKQUOTE", "SECTION", "ARTICLE",
    "HEADER", "FOOTER", "MAIN", "NAV", "ASIDE", "FIGURE", "FIGCAPTION", "FORM", "HR", "PRE",
    "DD", "DL", "DT", "H1", "H2", "H3", "H4", "H5", "H6",
]

private func closesImplicitly(top name: String, on new: String) -> Bool {
    switch name {
    case "P":
        return paragraphClosers.contains(new)
    case "LI":
        return new == "LI"
    case "TR":
        return new == "TR" || new == "TBODY" || new == "THEAD" || new == "TFOOT"
    case "TD", "TH":
        return new == "TD" || new == "TH" || new == "TR" || new == "TBODY" || new == "THEAD" || new == "TFOOT"
    case "DD", "DT":
        return new == "DD" || new == "DT"
    default:
        return false
    }
}

private let namedEntities: [String: String] = [
    "lt": "<",
    "gt": ">",
    "quot": "\"",
    "apos": "'",
    "nbsp": "\u{00A0}",
    "amp": "&",
]

/// Decodes the entities the import data actually uses: `&lt; &gt; &quot;
/// &apos; &nbsp; &amp;` plus numeric references (`&#39;`, `&#x27;`). Unknown
/// entities pass through unchanged.
public func decodeEntities(_ text: String) -> String {
    guard text.contains("&") else { return text }
    let scalars = Array(text.unicodeScalars)
    var out = String.UnicodeScalarView()
    out.reserveCapacity(scalars.count)
    var index = 0
    while index < scalars.count {
        guard scalars[index] == "&" else {
            out.append(scalars[index])
            index += 1
            continue
        }
        // Named: &word;
        var cursor = index + 1
        var name = String.UnicodeScalarView()
        while cursor < scalars.count, scalars[cursor].properties.isAlphabetic {
            name.append(scalars[cursor])
            cursor += 1
        }
        if !name.isEmpty, cursor < scalars.count, scalars[cursor] == ";",
           let replacement = namedEntities[String(name)] {
            out.append(contentsOf: replacement.unicodeScalars)
            index = cursor + 1
            continue
        }
        // Numeric: &#123; or &#xAB;
        if index + 1 < scalars.count, scalars[index + 1] == "#" {
            var digits = String.UnicodeScalarView()
            var digitCursor = index + 2
            var isHex = false
            if digitCursor < scalars.count, scalars[digitCursor] == "x" || scalars[digitCursor] == "X" {
                isHex = true
                digitCursor += 1
            }
            while digitCursor < scalars.count, isHexDigit(scalars[digitCursor], hex: isHex) {
                digits.append(scalars[digitCursor])
                digitCursor += 1
            }
            if !digits.isEmpty, digitCursor < scalars.count, scalars[digitCursor] == ";",
               let code = UInt32(String(digits), radix: isHex ? 16 : 10),
               code >= 1, code <= 0x10FFFF, let scalar = Unicode.Scalar(code) {
                out.append(scalar)
                index = digitCursor + 1
                continue
            }
        }
        // Not a recognized reference: literal ampersand.
        out.append("&")
        index += 1
    }
    return String(out)
}

private func isHexDigit(_ scalar: Unicode.Scalar, hex: Bool) -> Bool {
    if hex {
        return ("0"..."9").contains(String(scalar)) || ("a"..."f").contains(String(scalar).lowercased())
    }
    return ("0"..."9").contains(String(scalar))
}

private func isTagNameStart(_ scalar: Unicode.Scalar) -> Bool {
    ("a"..."z").contains(String(scalar)) || ("A"..."Z").contains(String(scalar))
}

private func isTagNameChar(_ scalar: Unicode.Scalar) -> Bool {
    isTagNameStart(scalar) || ("0"..."9").contains(String(scalar)) || scalar == "-" || scalar == "_" || scalar == ":" || scalar == "."
}

private func isSpace(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar {
    case " ", "\t", "\n", "\r", "\u{0C}":
        return true
    default:
        return false
    }
}

/// Parses HTML into a tree rooted at a synthetic `#document` element.
/// Tolerant by design: unclosed tags are closed implicitly (`p`, `li`, `tr`,
/// `td`/`th`, `dd`/`dt`), stray end tags are ignored, `script`/`style` bodies
/// are consumed as raw text, and `script`/`style`/`noscript`/`template`/`svg`
/// subtrees are dropped entirely.
public func parseHtml(_ html: String) -> HtmlNode {
    let root = HtmlNode(kind: .element(name: "#document", attributes: [:]))
    var stack: [HtmlNode] = [root]
    let scalars = Array(html.unicodeScalars)
    let count = scalars.count

    func appendText(_ raw: String) {
        guard !raw.isEmpty else { return }
        stack.last!.append(HtmlNode(kind: .text(decodeEntities(raw))))
    }

    func hasPrefix(_ at: Int, _ prefix: String) -> Bool {
        let chars = Array(prefix.unicodeScalars)
        guard at + chars.count <= count else { return false }
        return zip(at..<count, chars).allSatisfy { offset, char in scalars[offset] == char }
    }

    func caseInsensitivePrefix(_ at: Int, _ prefix: String) -> Bool {
        let chars = Array(prefix.lowercased().unicodeScalars)
        guard at + chars.count <= count else { return false }
        return zip(at..<count, chars).allSatisfy { offset, char in
            String(scalars[offset]).lowercased() == String(char)
        }
    }

    var index = 0
    while index < count {
        guard scalars[index] == "<" else {
            var end = index
            while end < count && scalars[end] != "<" { end += 1 }
            appendText(String(String.UnicodeScalarView(scalars[index..<end])))
            index = end
            continue
        }
        guard index + 1 < count else {
            appendText("<")
            index += 1
            continue
        }
        let next = scalars[index + 1]

        if next == "!" {
            if hasPrefix(index, "<!--") {
                var end = index + 4
                while end + 3 <= count, !(scalars[end] == "-" && scalars[end + 1] == "-" && scalars[end + 2] == ">") { end += 1 }
                let contentEnd = min(end, count)
                stack.last!.append(HtmlNode(kind: .comment(String(String.UnicodeScalarView(scalars[(index + 4)..<contentEnd])))))
                index = end + 3 <= count ? end + 3 : count
            } else if hasPrefix(index, "<![CDATA[") {
                var end = index + 9
                while end + 3 <= count, !(scalars[end] == "]" && scalars[end + 1] == "]" && scalars[end + 2] == ">") { end += 1 }
                let contentEnd = min(end, count)
                stack.last!.append(HtmlNode(kind: .cdata(String(String.UnicodeScalarView(scalars[(index + 9)..<contentEnd])))))
                index = end + 3 <= count ? end + 3 : count
            } else {
                // Doctype and unknown declarations: skip to '>'.
                var end = index
                while end < count && scalars[end] != ">" { end += 1 }
                index = end < count ? end + 1 : count
            }
            continue
        }

        if next == "/" {
            var cursor = index + 2
            var name = ""
            while cursor < count && isTagNameChar(scalars[cursor]) {
                name.unicodeScalars.append(scalars[cursor])
                cursor += 1
            }
            while cursor < count && scalars[cursor] != ">" { cursor += 1 }
            index = cursor < count ? cursor + 1 : count
            let tagName = name.uppercased()
            if let at = stack.lastIndex(where: { $0.tagName == tagName }) {
                stack.removeSubrange(at...)
            }
            continue
        }

        if isTagNameStart(next) {
            var cursor = index + 1
            var name = ""
            while cursor < count && isTagNameChar(scalars[cursor]) {
                name.unicodeScalars.append(scalars[cursor])
                cursor += 1
            }
            var attributes: [String: String] = [:]
            var selfClosing = false
            attributeLoop: while cursor < count {
                while cursor < count && isSpace(scalars[cursor]) { cursor += 1 }
                if cursor >= count { break }
                if scalars[cursor] == ">" {
                    cursor += 1
                    break
                }
                if scalars[cursor] == "/" {
                    if cursor + 1 < count && scalars[cursor + 1] == ">" {
                        selfClosing = true
                        cursor += 2
                        break attributeLoop
                    }
                    cursor += 1
                    continue
                }
                let nameStart = cursor
                while cursor < count, !isSpace(scalars[cursor]), scalars[cursor] != "=", scalars[cursor] != ">", scalars[cursor] != "/" {
                    cursor += 1
                }
                let attributeName = String(String.UnicodeScalarView(scalars[nameStart..<cursor])).lowercased()
                if attributeName.isEmpty {
                    cursor += 1
                    continue
                }
                while cursor < count && isSpace(scalars[cursor]) { cursor += 1 }
                var value = ""
                if cursor < count && scalars[cursor] == "=" {
                    cursor += 1
                    while cursor < count && isSpace(scalars[cursor]) { cursor += 1 }
                    if cursor < count && (scalars[cursor] == "\"" || scalars[cursor] == "'") {
                        let quote = scalars[cursor]
                        cursor += 1
                        let valueStart = cursor
                        while cursor < count && scalars[cursor] != quote { cursor += 1 }
                        value = decodeEntities(String(String.UnicodeScalarView(scalars[valueStart..<cursor])))
                        if cursor < count { cursor += 1 }
                    } else {
                        let valueStart = cursor
                        while cursor < count, !isSpace(scalars[cursor]), scalars[cursor] != ">" {
                            cursor += 1
                        }
                        value = decodeEntities(String(String.UnicodeScalarView(scalars[valueStart..<cursor])))
                    }
                }
                if attributes[attributeName] == nil {
                    attributes[attributeName] = value
                }
            }
            index = cursor
            let tagName = name.uppercased()

            // Implicitly close open elements this start tag ends.
            while stack.count > 1, let top = stack.last!.tagName, closesImplicitly(top: top, on: tagName) {
                stack.removeLast()
            }

            let element = HtmlNode(kind: .element(name: tagName, attributes: attributes))
            let isDropped = droppedSubtrees.contains(tagName)
            if !isDropped {
                stack.last!.append(element)
            }

            if tagName == "SCRIPT" || tagName == "STYLE" {
                // Raw text: consume everything up to the real end tag.
                var end = index
                while end < count, !caseInsensitivePrefix(end, "</\(tagName.lowercased())") { end += 1 }
                index = end
                if let at = stack.lastIndex(where: { $0 === element }) {
                    stack.removeSubrange(at...)
                }
                continue
            }
            if !selfClosing && !voidElements.contains(tagName) {
                stack.append(element)
            }
            continue
        }

        // '<' followed by anything else is literal text.
        appendText("<")
        index += 1
    }
    return root
}

// MARK: - Text extraction

/// Elements that become paragraph breaks on both sides.
private let blockElements: Set<String> = ["P", "DIV", "LI", "BLOCKQUOTE", "SECTION", "ARTICLE", "TR", "DD"]

/// Elements whose text never belongs to lyrics.
private let hiddenElements: Set<String> = ["SCRIPT", "STYLE", "NOSCRIPT", "TEMPLATE"]

/// Normalizes extracted text the way the web import does: CRLF becomes LF,
/// each line has runs of spaces/tabs collapsed and is trimmed, 3+ newlines
/// collapse to one blank line, and the result is trimmed.
public func collapseWhitespace(_ text: String) -> String {
    let withoutCR = text.replacingOccurrences(of: "\r\n", with: "\n")
    var lines: [String] = []
    for line in withoutCR.components(separatedBy: "\n") {
        let collapsed = line.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
        lines.append(collapsed.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    var joined = lines.joined(separator: "\n")
    joined = joined.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
    return joined.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Text of a subtree with `<br>` turned into newlines and block elements
/// (`p`, `div`, `li`, `blockquote`, `section`, `article`, `tr`, `dd`) turned
/// into paragraph breaks on both sides. Runs of breaks collapse to a single
/// blank line and every line is trimmed, matching the web `extractLines`.
public func extractLines(_ root: HtmlNode) -> String {
    var out = ""
    func walk(_ node: HtmlNode) {
        for child in node.children {
            switch child.kind {
            case .text(let text):
                out += text
            case .element(let name, _):
                if hiddenElements.contains(name) { continue }
                if name == "BR" {
                    out += "\n"
                } else if blockElements.contains(name) {
                    out += "\n\n"
                    walk(child)
                    out += "\n\n"
                } else {
                    walk(child)
                }
            case .comment, .cdata:
                continue
            }
        }
    }
    walk(root)
    return collapseWhitespace(out)
}

/// Reads a fragment or whole document of HTML as plain lyric lines: script,
/// style, noscript, template subtrees are removed, and — since the tolerant
/// parser has no synthetic `<body>` — head-only elements (`head`, `title`,
/// `meta`, `link`, `base`) are dropped too, so page metadata never leaks into
/// the lyrics. The web `htmlToLyrics` behaves the same for real documents.
public func htmlToLyrics(_ html: String) -> String {
    let doc = parseHtml(html)
    doc.removeSubtrees("script,style,noscript,template")
    doc.removeSubtrees("head,title,meta,link,base")
    return extractLines(doc)
}
