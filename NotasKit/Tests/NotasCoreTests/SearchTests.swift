import XCTest
@testable import NotasCore

final class SearchTests: XCTestCase {
    private func song(
        _ id: String,
        title: String = "Sin título",
        artist: String = "",
        lyrics: String = "",
        tags: [String] = [],
        updatedAt: Double = 1
    ) -> Song {
        Song(id: id, title: title, artist: artist, lyrics: lyrics, tags: tags, createdAt: 1, updatedAt: updatedAt)
    }

    private func makeSongs() -> [Song] {
        [
            song(
                "corazon",
                title: "Corazón de Luna",
                artist: "Los Marcianos",
                lyrics: "Camino por la ciudad\nbuscando una canción\nque hable de vos",
                tags: ["pop", "clásico"],
                updatedAt: 3
            ),
            song(
                "otra",
                title: "Otra Canción",
                artist: "Distinto",
                lyrics: "la luna llena sobre el mar\nnada más",
                tags: ["rock"],
                updatedAt: 5
            ),
            song(
                "tercera",
                title: "Mar Adentro",
                artist: "Alguien",
                lyrics: "el mar y la luna\nluna llena y mar\ntodo el mar",
                tags: ["folk"],
                updatedAt: 1
            ),
        ]
    }

    private var index: SearchIndex!

    override func setUp() {
        super.setUp()
        index = SearchIndex(songs: makeSongs())
    }

    private func ids(_ hits: [SearchHit]) -> [String] { hits.map(\.song.id) }

    // MARK: field matching

    func testFindsSongByAccentedTitleTypedWithoutAccents() {
        XCTAssertTrue(ids(search(index, "cancion")).contains("corazon"))
    }

    func testFindsSongByAWordThatOnlyAppearsInTheLyrics() {
        XCTAssertEqual(ids(search(index, "ciudad")), ["corazon"])
    }

    func testFindsASongByArtistAndByTag() {
        XCTAssertEqual(ids(search(index, "marcianos")), ["corazon"])
        XCTAssertEqual(ids(search(index, "clasico")), ["corazon"])
    }

    // MARK: AND semantics and relaxed tiers

    func testRequiresEveryWordOfTheQueryWhenThatIsPossible() {
        XCTAssertEqual(ids(search(index, "luna mar")).sorted(), ["otra", "tercera"])
        XCTAssertFalse(ids(search(index, "luna mar")).contains("corazon"))
    }

    func testPrefersTheWholeWordOverALongerWordThatStartsTheSame() {
        XCTAssertEqual(ids(search(index, "mar")).sorted(), ["otra", "tercera"])
    }

    func testFallsBackToPartialMatchesWhenNoSongHasEveryWord() {
        XCTAssertEqual(ids(search(index, "ciudad inexistente")), ["corazon"])
    }

    // MARK: last-word prefix

    func testMatchesTheLastWordAsAPrefixWhileTyping() {
        XCTAssertEqual(ids(search(index, "marc")), ["corazon"])
    }

    func testDoesNotPrefixMatchAFinishedWordAfterATrailingSpace() {
        XCTAssertEqual(search(index, "marc "), [])
    }

    // MARK: quoted phrases

    func testHonoursAQuotedPhraseAsContiguousWords() {
        XCTAssertEqual(ids(search(index, "\"luna llena\"")).sorted(), ["otra", "tercera"])
        XCTAssertEqual(search(index, "\"llena luna\""), [])
    }

    // MARK: ranking

    func testRanksATitleMatchAboveALyricMatch() {
        XCTAssertEqual(search(index, "luna").first?.song.title, "Corazón de Luna")
    }

    func testRanksAnExactTitleWordOverInitialsOverAnExactArtistWord() {
        let rank = SearchIndex(songs: [
            song("tit", title: "Cdl de Noche", updatedAt: 3),
            song("ini", title: "Corazón de Luna", updatedAt: 2),
            song("art", title: "Otra Cosa", artist: "Cdl", updatedAt: 1),
        ])
        let hits = search(rank, "cdl")
        XCTAssertEqual(ids(hits), ["tit", "ini", "art"])
        XCTAssertEqual(hits[1].score, 11.5, accuracy: 0.00001)
        XCTAssertEqual(hits[2].score, 11.2, accuracy: 0.00001)
    }

    // MARK: initials

    func testFindsASongByTheInitialsOfItsTitleWords() {
        XCTAssertTrue(ids(search(index, "cdl")).contains("corazon"))
    }

    func testMatchesTheInitialsAsAPrefixWhileTyping() {
        XCTAssertTrue(ids(search(index, "cd")).contains("corazon"))
    }

    func testDoesNotMatchInitialsForAFinishedWordAfterATrailingSpace() {
        XCTAssertEqual(search(index, "cdl "), [])
    }

    func testDoesNotMatchInitialsWithAMultiWordQuery() {
        XCTAssertEqual(search(index, "cdl xyz"), [])
    }

    func testMatchesInitialsWhenTheTitleCarriesNumberingOrExtraWordsInFront() {
        let messy = SearchIndex(songs: [
            song("num", title: "01 - Corazón de Luna", updatedAt: 2),
            song("dash", title: "Los Marcianos - Corazón de Luna", updatedAt: 1),
        ])
        XCTAssertEqual(ids(search(messy, "cdl")).sorted(), ["dash", "num"])
    }

    func testMatchesInitialsThatSkipTheConnectorWordsOfTheTitle() {
        XCTAssertTrue(ids(search(index, "cl")).contains("corazon"))
    }

    func testKeepsTheShorthandWhenTheTitleHasATailInBrackets() {
        let tail = SearchIndex(songs: [song("vivo", title: "Corazón de Luna (en vivo)", updatedAt: 1)])
        XCTAssertEqual(ids(search(tail, "cdl")), ["vivo"])
        XCTAssertEqual(ids(search(tail, "clv")), ["vivo"])
    }

    func testDoesNotMatchInitialsInsideAQuotedPhrase() {
        XCTAssertEqual(search(index, "\"cdl\""), [])
        XCTAssertFalse(ids(search(index, "\"llena\" cdl")).contains("corazon"))
    }

    func testDoesNotUseInitialsForASingleTypedCharacter() {
        XCTAssertEqual(ids(search(index, "c")), ["otra", "corazon"])
    }

    func testFoldsAccentsOnTheFirstLetterOfATitleWord() {
        let accented = SearchIndex(songs: makeSongs() + [
            song("arbol", title: "Árbol de Luna", lyrics: "sombra", tags: ["folk"], updatedAt: 0),
        ])
        XCTAssertEqual(ids(search(accented, "adl")), ["arbol"])
        XCTAssertTrue(ids(search(accented, "ad")).contains("arbol"))
        XCTAssertTrue(ids(search(accented, "ÁD")).contains("arbol"))
    }

    func testNeverListsASongTwiceWhenTheWordAndTheInitialsBothMatch() {
        let both = SearchIndex(songs: [song("both", title: "Cd de Luna", lyrics: "x", updatedAt: 2)])
        XCTAssertEqual(ids(search(both, "cd")), ["both"])
    }

    // MARK: empty and unmatched queries

    func testReturnsEverythingNewestFirstForAnEmptyQuery() {
        XCTAssertEqual(ids(search(index, "   ")), ["otra", "corazon", "tercera"])
    }

    func testReturnsEverythingWithScoreZeroForAnEmptyQuery() {
        let hits = search(index, "   ")
        XCTAssertEqual(hits.count, 3)
        XCTAssertTrue(hits.allSatisfy { $0.score == 0 })
        XCTAssertTrue(hits.allSatisfy { $0.matched.isEmpty })
    }

    func testReturnsNothingForAWordThatDoesNotExist() {
        XCTAssertEqual(search(index, "zzzz"), [])
    }

    // MARK: matched terms and snippet

    func testReportsTheMatchedTermsAndALyricSnippet() {
        let hit = search(index, "ciudad").first
        XCTAssertEqual(hit?.matched, ["ciudad"])
        XCTAssertEqual(hit?.snippet, "Camino por la ciudad")
    }

    func testSnippetPrefersTheLineContainingATermOverTheFirstLine() {
        let hit = search(index, "cancion").first(where: { $0.song.id == "corazon" })
        XCTAssertEqual(hit?.snippet, "buscando una canción")
    }

    func testSnippetForAnEmptyQueryIsTheFirstNonEmptyLine() {
        let hit = search(index, "   ").first
        XCTAssertEqual(hit?.snippet, "la luna llena sobre el mar")
    }

    func testSnippetIsTruncatedWithAnEllipsis() {
        let long = SearchIndex(songs: [song("larga", title: "Larga", lyrics: String(repeating: "x", count: 200))])
        let snippet = search(long, "larga").first?.snippet ?? ""
        XCTAssertEqual(snippet.count, 160)
        XCTAssertEqual(snippet.last, "…")
    }

    // MARK: limit

    func testRespectsTheResultLimit() {
        XCTAssertEqual(search(index, "luna", limit: 1).count, 1)
        XCTAssertEqual(search(index, "luna", limit: 2).count, 2)
    }

    func testDefaultsToTheFullResultSet() {
        XCTAssertEqual(search(index, "luna").count, 3)
    }

    // MARK: tag filter

    func testTagFilterKeepsOnlySongsTaggedExactly() {
        XCTAssertEqual(ids(search(index, "luna", tagFilter: "folk")), ["tercera"])
        XCTAssertEqual(ids(search(index, "", tagFilter: "pop")), ["corazon"])
        XCTAssertEqual(search(index, "luna", tagFilter: "fol").count, 0)
    }

    // MARK: rebuild

    func testRefreshesResultsAfterTheIndexIsRebuilt() {
        let grown = SearchIndex(songs: makeSongs() + [song("nueva", title: "Zzz única", lyrics: "zzz")])
        XCTAssertEqual(search(grown, "zzz").count, 1)
    }
}
