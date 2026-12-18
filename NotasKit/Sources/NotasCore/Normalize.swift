import Foundation

/// Lowercases one character and drops its diacritics ("Ñ" -> "n", "á" -> "a").
/// Ordinal indicators are typography, not words, so they vanish.
public func normalizeChar(_ char: Character) -> String {
    var folded = String(char).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
    folded = folded.replacingOccurrences(of: "\u{00BA}", with: "").replacingOccurrences(of: "\u{00AA}", with: "")
    return folded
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

/// Search form of a text: lowercase, accent-free, punctuation collapsed to
/// single spaces. Applied per character so ranges can be mapped back to the
/// original string (see `Highlight`).
public func normalize(_ text: String) -> String {
    var out = ""
    var pendingSpace = false
    for char in text {
        let folded = normalizeChar(char)
        if folded.isEmpty { continue }
        if folded.unicodeScalars.allSatisfy(isWordScalar) {
            if pendingSpace && !out.isEmpty { out.append(" ") }
            pendingSpace = false
            out.append(folded)
        } else {
            pendingSpace = true
        }
    }
    return out
}

public func tokenize(_ text: String) -> [String] {
    let norm = normalize(text)
    return norm.isEmpty ? [] : norm.split(separator: " ").map(String.init)
}
