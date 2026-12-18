import XCTest
@testable import NotasCore

/// Builds a minimal ustar archive so the parser is tested against real tar
/// bytes (port of the web `testUtils/makeTar.ts`).
func makeTar(_ files: [(name: String, prefix: String, text: String)]) -> Data {
    var out = Data()

    func put(_ text: String, into header: inout [UInt8], at offset: Int) {
        let bytes = Array(text.utf8)
        header.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
    }

    for file in files {
        let data = Data(file.text.utf8)
        var header = [UInt8](repeating: 0, count: 512)
        let nameBytes = Array(file.name.utf8.prefix(100))
        header.replaceSubrange(0..<nameBytes.count, with: nameBytes)
        let prefixBytes = Array(file.prefix.utf8.prefix(155))
        if !prefixBytes.isEmpty {
            header.replaceSubrange(345..<(345 + prefixBytes.count), with: prefixBytes)
        }
        put("0000644\0", into: &header, at: 100)
        put("0000000\0", into: &header, at: 108)
        put("0000000\0", into: &header, at: 116)
        var size = String(data.count, radix: 8)
        if size.count < 11 { size = String(repeating: "0", count: 11 - size.count) + size }
        put("\(size)\0", into: &header, at: 124)
        put("00000000000\0", into: &header, at: 136)
        header[156] = UInt8(ascii: "0")
        put("ustar\0", into: &header, at: 257)
        put("00", into: &header, at: 263)
        // Checksum: spaces while summing, then the octal value.
        for index in 148..<156 { header[index] = 32 }
        let sum = header.reduce(0) { $0 + Int($1) }
        var checksum = String(sum, radix: 8)
        if checksum.count < 6 { checksum = String(repeating: "0", count: 6 - checksum.count) + checksum }
        put("\(checksum)\0 ", into: &header, at: 148)

        out.append(contentsOf: header)
        out.append(data)
        let padding = (512 - (data.count % 512)) % 512
        out.append(contentsOf: [UInt8](repeating: 0, count: padding))
    }
    out.append(contentsOf: [UInt8](repeating: 0, count: 1024))
    return out
}

/// Convenience without a ustar prefix.
func makeTar(_ files: [(name: String, text: String)]) -> Data {
    makeTar(files.map { ($0.name, "", $0.text) })
}

final class TarTests: XCTestCase {
    func testReadsFileNamesAndContents() {
        let tar = makeTar([("abc/Note.znel", "hola"), ("otra.txt", "mundo")])
        let entries = readTar(tar)
        XCTAssertEqual(entries.map(\.name), ["abc/Note.znel", "otra.txt"])
        XCTAssertEqual(String(decoding: entries[0].data, as: UTF8.self), "hola")
        XCTAssertEqual(String(decoding: entries[1].data, as: UTF8.self), "mundo")
    }

    func testReadsDataCrossingBlockBoundaries() {
        let text = String(repeating: "x", count: 700)
        let entries = readTar(makeTar([("big.bin", text)]))
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].data.count, 700)
        XCTAssertEqual(String(decoding: entries[0].data, as: UTF8.self), text)
    }

    func testJoinsTheUstarPrefix() {
        let tar = makeTar([("Note.znel", "dir/sub", "contenido")])
        let entries = readTar(tar)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].name, "dir/sub/Note.znel")
        XCTAssertEqual(String(decoding: entries[0].data, as: UTF8.self), "contenido")
    }

    func testReturnsNothingForAnEmptyArchive() {
        XCTAssertEqual(readTar(Data(count: 1024)), [])
    }

    func testIgnoresNonFileEntries() {
        // Typeflag '5' (directory) and an unnamed header are skipped.
        let tar = makeTar([("readme.txt", "nada")])
        var bytes = [UInt8](tar)
        // The first header is the readme; make a second header a directory.
        var dirHeader = [UInt8](repeating: 0, count: 512)
        let name = Array("carpeta".utf8)
        dirHeader.replaceSubrange(0..<name.count, with: name)
        dirHeader[156] = UInt8(ascii: "5")
        bytes.replaceSubrange(1024..<1536, with: dirHeader)
        let entries = readTar(Data(bytes))
        XCTAssertEqual(entries.map(\.name), ["readme.txt"])
    }

    func testTruncatedDataIsClampedNotFatal() {
        let full = makeTar([("a.txt", String(repeating: "y", count: 40))])
        let truncated = full.prefix(full.count - 512) // drop part of the file data
        let entries = readTar(Data(truncated))
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].data.count, 40)
    }
}
