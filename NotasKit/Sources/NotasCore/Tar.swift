import Foundation

/// One file inside an uncompressed tar archive.
public struct TarEntry: Equatable, Sendable {
    /// Path as written in the header (ustar prefix joined with `/`).
    public let name: String
    public let data: Data

    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

private func tarField(_ header: [UInt8], _ start: Int, _ length: Int) -> String {
    guard start < header.count else { return "" }
    let end = min(start + length, header.count)
    let raw = header[start..<end]
    // Everything from the first NUL on is padding, then trim whitespace.
    let bytes = raw.prefix { $0 != 0 }
    return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
}

/// Minimal tar reader, enough for the Znote export where every `.znote` file
/// is an uncompressed tar holding a single `Note.znel` document: 512-byte
/// blocks, names in bytes 0-99, ustar prefix at 345-499 (only when the magic
/// at 257 is `ustar`), octal size at 124-135, regular files only (typeflag
/// `0` or NUL), a zero block terminates, and data is padded to 512 bytes.
public func readTar(_ data: Data) -> [TarEntry] {
    let bytes = [UInt8](data)
    var entries: [TarEntry] = []
    var offset = 0

    while offset + 512 <= bytes.count {
        let header = Array(bytes[offset..<(offset + 512)])
        if header.allSatisfy({ $0 == 0 }) { break }

        let name = tarField(header, 0, 100)
        let prefix = tarField(header, 257, 6) == "ustar" ? tarField(header, 345, 155) : ""
        let size = Int(tarField(header, 124, 12), radix: 8) ?? 0
        let typeFlag = Character(UnicodeScalar(header[156]))
        let dataStart = offset + 512

        if !name.isEmpty && (typeFlag == "0" || typeFlag == "\0") {
            let end = min(dataStart + size, bytes.count)
            entries.append(TarEntry(name: prefix.isEmpty ? name : "\(prefix)/\(name)", data: Data(bytes[dataStart..<end])))
        }

        offset = dataStart + ((size + 511) / 512) * 512
        if size == 0 && name.isEmpty { break }
    }

    return entries
}
