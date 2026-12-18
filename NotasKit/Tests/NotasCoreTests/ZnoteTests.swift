import XCTest
@testable import NotasCore

final class ZnoteTests: XCTestCase {
    private let note = """
    <?xml version="1.0" encoding="UTF-8"?>
    <ZNote znelVersion="1" znmlVersion="1">
        <ZMeta>
            <ZTitle>Gabino</ZTitle>
            <ZNoteType typeVersion="1">note/mixed</ZNoteType>
        </ZMeta>
        <ZContent><![CDATA[<content><div><div>Gabino Barrera no entendía razones<br/>andando en la borrachera</div><div>Usaba pistolas con séis cargadoras<br/>le daba gusto a cualquiera.</div></div></content>]]></ZContent>
    </ZNote>
    """

    // MARK: parseZnel

    func testReadsTheTitleAndTurnsTheNoteBodyIntoLyricLines() {
        XCTAssertEqual(
            parseZnel(note),
            ImportedSong(
                title: "Gabino",
                artist: "",
                lyrics: "Gabino Barrera no entendía razones\nandando en la borrachera\n\nUsaba pistolas con séis cargadoras\nle daba gusto a cualquiera."
            )
        )
    }

    func testDecodesEntitiesInTheTitleAndSplitsTitleArtist() {
        let xml = note.replacingOccurrences(of: "<ZTitle>Gabino</ZTitle>", with: "<ZTitle>Luna &amp; Sol - Los Marcianos</ZTitle>")
        let song = parseZnel(xml)
        XCTAssertEqual(song?.title, "Luna & Sol")
        XCTAssertEqual(song?.artist, "Los Marcianos")
    }

    func testNamesAnUntitledNoteAfterItsFirstLine() {
        let xml = note.replacingOccurrences(of: "<ZTitle>Gabino</ZTitle>", with: "<ZTitle>Untitled</ZTitle>")
        XCTAssertEqual(parseZnel(xml)?.title, "Gabino Barrera no entendía razones")
    }

    func testUntitledDetectionIsCaseInsensitiveAndFirstLineIsSlicedTo60() {
        let long = String(repeating: "a", count: 70)
        let xml = note
            .replacingOccurrences(of: "<ZTitle>Gabino</ZTitle>", with: "<ZTitle>SIN NOMBRE</ZTitle>")
            .replacingOccurrences(of: "Gabino Barrera no entendía razones", with: long)
        XCTAssertEqual(parseZnel(xml)?.title, String(repeating: "a", count: 60))
    }

    func testIgnoresScriptContentAndReturnsNilWithoutABody() {
        let withScript = note.replacingOccurrences(of: "<content>", with: "<content><script>var x = 1</script>")
        XCTAssertFalse(parseZnel(withScript)?.lyrics.contains("var x") ?? true)
        XCTAssertNil(parseZnel("<ZNote><ZTitle>x</ZTitle></ZNote>"))
    }

    func testReturnsNilWithoutCdata() {
        XCTAssertNil(parseZnel("<ZNote><ZContent>sin cdata</ZContent></ZNote>"))
    }

    // MARK: parseZnote

    func testReadsAZnoteArchiveEndToEnd() {
        let song = parseZnote(makeTar([("3jvid/Note.znel", note)]))
        XCTAssertEqual(song?.title, "Gabino")
        XCTAssertEqual(song?.artist, "")
        XCTAssertTrue(song?.lyrics.contains("borrachera") ?? false)
    }

    func testZnoteLookupIsCaseInsensitive() {
        XCTAssertEqual(parseZnote(makeTar([("x/noTE.ZNEL", note)]))?.title, "Gabino")
    }

    func testReturnsNilWhenTheArchiveHasNoNoteInside() {
        XCTAssertNil(parseZnote(makeTar([("readme.txt", "nada")])))
    }

    // MARK: splitTitleArtist

    func testSplitTitleArtistUsesTheFirstRecognizedSeparator() {
        XCTAssertEqual(splitTitleArtist("Corazón – Los Marcianos").artist, "Los Marcianos")
        XCTAssertEqual(splitTitleArtist("Corazón — Los Marcianos").artist, "Los Marcianos")
        XCTAssertEqual(splitTitleArtist("Corazón | Los Marcianos").artist, "Los Marcianos")
        XCTAssertEqual(splitTitleArtist("Cielo por Dentro").artist, "Dentro")
        XCTAssertEqual(splitTitleArtist("Luna").artist, "")
        XCTAssertEqual(splitTitleArtist("Luna -").title, "Luna -")
        XCTAssertEqual(splitTitleArtist("  Uno   Dos  -  Tres ").title, "Uno Dos")
        XCTAssertEqual(splitTitleArtist("  Uno   Dos  -  Tres ").artist, "Tres")
    }
}
