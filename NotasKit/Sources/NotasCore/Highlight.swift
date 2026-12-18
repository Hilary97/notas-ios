import Foundation

/// A half-open range of character offsets into the original string:
/// `start` inclusive, `end` exclusive.
public struct MatchRange: Equatable, Sendable {
    public var start: Int
    public var end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}

/// One piece of a split string: either plain text or a matched run to mark.
public struct Segment: Equatable, Sendable {
    public var text: String
    public var hit: Bool

    public init(text: String, hit: Bool) {
        self.text = text
        self.hit = hit
    }
}

private func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
         .decimalNumber, .letterNumber, .otherNumber:
        return true
    default:
        return false
    }
}

private func isWordCharacter(_ char: Character) -> Bool {
    char.unicodeScalars.allSatisfy(isWordScalar)
}

/// Normalizes while remembering, for every normalized character, its source
/// offset in `chars` (a character is one Swift `Character`, so offsets index
/// `Array(text)`).
private func normalizeWithMap(_ chars: [Character]) -> (norm: [Character], source: [Int]) {
    var norm: [Character] = []
    var source: [Int] = []
    var pendingSpace = false
    for (i, char) in chars.enumerated() {
        let folded = normalizeChar(char)
        if folded.isEmpty { continue }
        if folded.unicodeScalars.allSatisfy(isWordScalar) {
            if pendingSpace && !norm.isEmpty {
                norm.append(" ")
                source.append(i)
            }
            pendingSpace = false
            for piece in folded {
                norm.append(piece)
                source.append(i)
            }
        } else {
            pendingSpace = true
        }
    }
    return (norm, source)
}

private func firstOccurrence(of pattern: [Character], in chars: [Character], from: Int) -> Int? {
    guard !pattern.isEmpty, pattern.count <= chars.count else { return nil }
    var i = max(0, from)
    while i <= chars.count - pattern.count {
        if chars[i] == pattern[0] {
            var matched = true
            for j in 1..<pattern.count where chars[i + j] != pattern[j] {
                matched = false
                break
            }
            if matched { return i }
        }
        i += 1
    }
    return nil
}

/// Character ranges in `text` that match any of `terms` (prefix match, accent
/// and case insensitive). Used to wrap matches in a highlight without touching
/// the original text. Offsets count Swift `Character`s of `text`.
public func matchRanges(_ text: String, _ terms: [String]) -> [MatchRange] {
    let wanted = terms
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { !$0.isEmpty }
    if wanted.isEmpty || text.isEmpty { return [] }

    let chars = Array(text)
    let mapped = normalizeWithMap(chars)
    if mapped.norm.isEmpty { return [] }

    var ranges: [MatchRange] = []
    for term in wanted {
        let pattern = Array(term)
        var from = 0
        while let at = firstOccurrence(of: pattern, in: mapped.norm, from: from) {
            from = at + pattern.count
            // Skip occurrences in the middle of a longer word.
            if at > 0, isWordCharacter(mapped.norm[at - 1]) { continue }
            let start = mapped.source[at]
            let end = mapped.source[at + pattern.count - 1]
            ranges.append(MatchRange(start: start, end: end + 1))
        }
    }

    ranges.sort { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
    var merged: [MatchRange] = []
    for range in ranges {
        if let last = merged.last, range.start <= last.end {
            merged[merged.count - 1].end = max(last.end, range.end)
        } else {
            merged.append(range)
        }
    }
    return merged
}

/// Splits `text` into alternating plain/marked segments for rendering.
public func splitByMatches(_ text: String, _ terms: [String]) -> [Segment] {
    let ranges = matchRanges(text, terms)
    if ranges.isEmpty { return [Segment(text: text, hit: false)] }
    let chars = Array(text)
    var parts: [Segment] = []
    var cursor = 0
    for range in ranges {
        if range.start > cursor {
            parts.append(Segment(text: String(chars[cursor..<range.start]), hit: false))
        }
        parts.append(Segment(text: String(chars[range.start..<range.end]), hit: true))
        cursor = range.end
    }
    if cursor < chars.count {
        parts.append(Segment(text: String(chars[cursor...]), hit: false))
    }
    return parts
}
