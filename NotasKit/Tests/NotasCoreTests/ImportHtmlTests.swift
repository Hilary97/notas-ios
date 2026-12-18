import XCTest
@testable import NotasCore

final class ImportHtmlTests: XCTestCase {
    // MARK: contenedores de canción

    func testReadsSongContainersWithTitleArtistAndLyrics() {
        let html = """
        <!doctype html><html><body>
          <div class="song">
            <h2>Corazón de Luna</h2>
            <p class="artist">Los Marcianos</p>
            <pre>Camino por la ciudad
        buscando una canción</pre>
          </div>
          <div class="song">
            <h2>Otra Canción</h2>
            <p class="artist">Distinto</p>
            <pre>la luna llena
        sobre el mar</pre>
          </div>
        </body></html>
        """

        let result = parseSongHtml(html)
        XCTAssertEqual(result.strategy, "contenedores de canción")
        XCTAssertEqual(result.songs, [
            ImportedSong(title: "Corazón de Luna", artist: "Los Marcianos", lyrics: "Camino por la ciudad\nbuscando una canción"),
            ImportedSong(title: "Otra Canción", artist: "Distinto", lyrics: "la luna llena\nsobre el mar"),
        ])
    }

    // MARK: títulos con su letra debajo

    func testReadsHeadingsFollowedByTheirLyricParagraphs() {
        let html = """
        <html><body><article>
          <h1>Canción A</h1>
          <p>línea uno</p>
          <p>línea dos</p>
          <h1>Canción B</h1>
          <p>otra letra</p>
        </article></body></html>
        """

        let result = parseSongHtml(html)
        XCTAssertEqual(result.strategy, "títulos con su letra debajo")
        XCTAssertEqual(result.songs.count, 2)
        XCTAssertEqual(result.songs[0].title, "Canción A")
        XCTAssertEqual(result.songs[0].lyrics, "línea uno\n\nlínea dos")
        XCTAssertEqual(result.songs[1].title, "Canción B")
        XCTAssertEqual(result.songs[1].lyrics, "otra letra")
    }

    // MARK: título y artista

    func testSplitsTitleArtistIntoBothFields() {
        let html = """
        <html><body>
          <h2 class="title">Luna - Los Marcianos</h2>
          <div class="song"><h2>Luna - Los Marcianos</h2><pre>letra</pre></div>
        </body></html>
        """

        let songs = parseSongHtml(html).songs
        XCTAssertEqual(songs.count, 1)
        XCTAssertEqual(songs[0].title, "Luna")
        XCTAssertEqual(songs[0].artist, "Los Marcianos")
        XCTAssertEqual(songs[0].lyrics, "letra")
    }

    // MARK: página de una sola letra

    func testReadsASingleSongPageUsingItsDocumentTitle() {
        let html = """
        <html><head><title>Mi Tema</title></head><body>
          <p>primera línea</p><p>segunda línea</p>
        </body></html>
        """

        let result = parseSongHtml(html)
        XCTAssertEqual(result.strategy, "página de una sola letra")
        XCTAssertEqual(result.songs.count, 1)
        XCTAssertEqual(result.songs[0].title, "Mi Tema")
        XCTAssertTrue(result.songs[0].lyrics.contains("primera línea"))
    }

    // MARK: exclusiones y limpieza

    func testNeverImportsScriptOrStyleTextAsLyrics() {
        let html = """
        <html><body><div class="song"><h2>Tema</h2>
          <script>var secreto = 'no'</script>
          <style>.x{color:red}</style>
          <pre>letra real</pre>
        </div></body></html>
        """

        let songs = parseSongHtml(html).songs
        XCTAssertEqual(songs[0].lyrics, "letra real")
    }

    func testCollapsesRunsOfBlankLinesAndTrailingSpaces() {
        let html = "<html><body><div class=\"song\"><h2>Tema</h2><pre>uno   \n\n\ndos    </pre></div></body></html>"
        let songs = parseSongHtml(html).songs
        XCTAssertEqual(songs[0].lyrics, "uno\n\ndos")
    }

    // MARK: dedupe

    func testDropsDuplicatedSongsFromTheSameFile() {
        let html = """
        <html><body>
          <div class="song"><h2>Igual</h2><pre>misma letra</pre></div>
          <div class="song"><h2>Igual</h2><pre>misma letra</pre></div>
        </body></html>
        """

        XCTAssertEqual(parseSongHtml(html).songs.count, 1)
    }

    // MARK: página sin letras

    func testReturnsAnEmptyResultInsteadOfJunkForAPageWithoutLyrics() {
        let html = "<html><head><title></title></head><body><nav>menu</nav></body></html>"
        XCTAssertEqual(parseSongHtml(html), ParsedHtml(songs: [], strategy: "sin coincidencias"))
    }
}
