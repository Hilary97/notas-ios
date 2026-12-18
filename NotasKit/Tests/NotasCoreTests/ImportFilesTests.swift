import XCTest
@testable import NotasCore

final class ImportFilesTests: XCTestCase {
    private let note = """
    <ZNote><ZMeta><ZTitle>Gabino</ZTitle></ZMeta>
    <ZContent><![CDATA[<content><div><div>Gabino Barrera no entendía razones<br/>andando en la borrachera</div></div></content>]]></ZContent></ZNote>
    """

    /// The thrown message, as the batch would collect it in `problems`.
    private func message(of error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }

    /// A Znote export for one titled note, as the dialog's file picker offers.
    private func note(_ title: String, lyrics: String = "línea uno\nlínea dos") -> Data {
        let brLyrics = lyrics.replacingOccurrences(of: "\n", with: "<br/>")
        let xml = """
        <ZNote><ZMeta><ZTitle>\(title)</ZTitle></ZMeta><ZContent><![CDATA[<content><div>\(brLyrics)</div></content>]]></ZContent></ZNote>
        """
        return makeTar([("abc/Note.znel", xml)])
    }

    private func meta(_ name: String, path: String) -> ImportFile {
        let json = "{\"data_type\":\"NOTEBOOK\",\"name\":\"\(name)\"}"
        return ImportFile(name: "meta.json", data: Data(json.utf8), relativePath: path)
    }

    // MARK: readImportFile

    func testReadsAZnoteExportFile() throws {
        let file = ImportFile(name: "abc.znote", data: makeTar([("abc/Note.znel", note)]))
        let result = try readImportFile(file)
        guard case .lyrics(let songs, let songNote) = result else { return XCTFail("expected lyrics, got \(result)") }
        XCTAssertEqual(songNote, "cuaderno Znote")
        XCTAssertEqual(songs.count, 1)
        XCTAssertEqual(songs[0].title, "Gabino")
        XCTAssertTrue(songs[0].lyrics.contains("andando en la borrachera"))
    }

    func testReadsAnHtmlPage() throws {
        let html = "<html><body><div class=\"song\"><h2>Otra</h2><pre>letra</pre></div></body></html>"
        let result = try readImportFile(ImportFile(name: "letras.html", data: Data(html.utf8)))
        guard case .lyrics(let songs, let note) = result else { return XCTFail("expected lyrics, got \(result)") }
        XCTAssertEqual(note, "contenedores de canción")
        XCTAssertEqual(songs.count, 1)
    }

    func testReadsAJsonBackupByExtension() throws {
        let backup = "{\"app\":\"letras\",\"version\":1,\"songs\":[{\"id\":\"x\",\"title\":\"T\",\"lyrics\":\"l\"}]}"
        let result = try readImportFile(ImportFile(name: "letras.json", data: Data(backup.utf8)))
        guard case .backup(let songs, let backupNote) = result else { return XCTFail("expected backup, got \(result)") }
        XCTAssertEqual(backupNote, "backup JSON")
        XCTAssertEqual(songs, [Song(id: "x", title: "T", artist: "", lyrics: "l", tags: [], createdAt: 0, updatedAt: 0)])
    }

    func testDetectsAJsonBackupWithoutTheRightExtension() throws {
        let backup = "{\"app\":\"letras\",\"version\":1,\"songs\":[{\"id\":\"x\",\"title\":\"T\",\"lyrics\":\"l\"}]}"
        let result = try readImportFile(ImportFile(name: "respaldo.txt", data: Data(backup.utf8)))
        guard case .backup = result else { return XCTFail("expected backup, got \(result)") }
    }

    func testFailsWithTheFileNameWhenThereIsNothingToRead() {
        XCTAssertThrowsError(try readImportFile(ImportFile(name: "vacio.html", data: Data("<html><body></body></html>".utf8)))) { error in
            XCTAssertTrue(self.message(of: error).contains("vacio.html"), "\(self.message(of: error))")
        }
        XCTAssertThrowsError(try readImportFile(ImportFile(name: "roto.znote", data: makeTar([("x.txt", "nada")])))) { error in
            XCTAssertTrue(self.message(of: error).contains("roto.znote"), "\(self.message(of: error))")
        }
    }

    // MARK: readImportFiles

    func testTagsEveryLyricWithItsNotebookNameTakenFromMetaJson() {
        let files = [
            meta("Mis Melodias", path: "export/nb191/meta.json"),
            ImportFile(name: "a.znote", data: note("Tema Uno"), relativePath: "export/nb191/a.znote"),
            ImportFile(name: "b.znote", data: note("Tema Dos"), relativePath: "export/nb191/b.znote"),
        ]

        let result = readImportFiles(files)
        XCTAssertEqual(result.notebooks, ["Mis Melodias"])
        XCTAssertEqual(result.problems, [])
        XCTAssertEqual(
            result.lyrics.map { [$0.title, $0.tag ?? ""] },
            [["Tema Uno", "Mis Melodias"], ["Tema Dos", "Mis Melodias"]]
        )
    }

    func testAssignsEachNoteTheNotebookFolderItLivesIn() {
        let files = [
            meta("Misa", path: "export/nb20/meta.json"),
            meta("Mis Melodias", path: "export/nb191/meta.json"),
            ImportFile(name: "c.znote", data: note("Cordero"), relativePath: "export/nb20/c.znote"),
            ImportFile(name: "s.znote", data: note("Señor"), relativePath: "export/nb191/s.znote"),
        ]

        let result = readImportFiles(files)
        XCTAssertEqual(result.lyrics.map { $0.tag }, ["Misa", "Mis Melodias"])
    }

    func testDoesNotTreatANotebookMetaJsonAsABrokenBackup() {
        let result = readImportFiles([meta("Misa", path: "x/meta.json")])
        XCTAssertEqual(result.problems, [])
        XCTAssertEqual(result.lyrics, [])
        XCTAssertEqual(result.backups, [])
    }

    func testLeavesLyricsUntaggedWhenTheFilesComeWithoutTheirFolder() {
        let result = readImportFiles([ImportFile(name: "suelta.znote", data: note("Suelta"))])
        XCTAssertEqual(result.lyrics.count, 1)
        XCTAssertNil(result.lyrics[0].tag)
    }

    func testCollectsTheFilesThatCouldNotBeReadWithoutFailingTheBatch() {
        let result = readImportFiles([
            ImportFile(name: "buena.znote", data: note("Buena")),
            ImportFile(name: "rota.html", data: Data("<html><body></body></html>".utf8)),
        ])
        XCTAssertEqual(result.lyrics.count, 1)
        XCTAssertEqual(result.problems.count, 1)
        XCTAssertTrue(result.problems[0].contains("rota.html"), "\(result.problems)")
    }
}
