import XCTest
@testable import NotasCore

final class DuplicatesTests: XCTestCase {
    private func song(_ id: String, title: String, artist: String = "", lyrics: String) -> Song {
        Song(id: id, title: title, artist: artist, lyrics: lyrics, tags: [], createdAt: 1, updatedAt: 1)
    }

    private func candidate(title: String, artist: String = "", lyrics: String) -> Song {
        song("candidate", title: title, artist: artist, lyrics: lyrics)
    }

    private func stanza(_ seed: String) -> String {
        [
            "primera línea de \(seed) con palabras propias",
            "segunda línea de \(seed) que tampoco se repite",
            "tercera línea de \(seed) para llegar al mínimo",
            "cuarta línea de \(seed) y un final distinto",
        ].joined(separator: "\n")
    }

    private lazy var library: [Song] = [
        song("a", title: "Corazón de Luna", artist: "Los Marcianos", lyrics: stanza("la luna")),
        song("b", title: "Sobre Mis Pies", artist: "", lyrics: stanza("el camino")),
        song("c", title: "Amor Eterno", artist: "Otro", lyrics: "otra letra completamente distinta\n\(String(repeating: "x", count: 60))"),
    ]

    private lazy var index = DuplicateIndex(songs: library)

    func testDetectsSameLyricsPublishedUnderAnotherTitle() {
        let match = index.find(song: candidate(title: "Corazón Lunar", artist: "Nadie", lyrics: stanza("la luna")))
        XCTAssertEqual(match?.reason, .lyrics)
        XCTAssertEqual(match?.score, 1)
        XCTAssertEqual(match?.song.id, "a")
    }

    func testDetectsSameTitleAndArtistIgnoringCaseAndAccents() {
        let match = index.find(song: candidate(title: "CORAZON de luna", artist: "los marcianos", lyrics: "nada parecido"))
        XCTAssertEqual(match?.reason, .title)
        XCTAssertEqual(match?.score, 1)
        XCTAssertEqual(match?.song.id, "a")
    }

    func testDetectsSameTitleWhenOneArtistIsEmpty() {
        let match = index.find(song: candidate(title: "Sobre Mis Pies", artist: "Alguien", lyrics: "letra nueva distinta"))
        XCTAssertEqual(match?.reason, .title)
        XCTAssertEqual(match?.song.id, "b")
    }

    func testDetectsNearlySameLyricsWithSimilarTitle() {
        let lyrics = "\(stanza("el camino"))\nquinta línea agregada después"
        let match = index.find(song: candidate(title: "Sobre Mis Pies (en vivo)", artist: "", lyrics: lyrics))
        XCTAssertEqual(match?.reason, .similar)
        XCTAssertEqual(match?.song.id, "b")
        XCTAssertGreaterThan(match?.score ?? 0, 0.6)
    }

    func testDoesNotConfuseDifferentSongsSharingACommonWord() {
        let lyrics = "camino distinto con otras palabras\n\(String(repeating: "y", count: 80))"
        XCTAssertNil(index.find(song: candidate(title: "Amor de Verano", artist: "Otro", lyrics: lyrics)))
    }

    func testNeverTreatsEmptyOrVeryShortLyricsAsDuplicate() {
        XCTAssertNil(index.find(song: candidate(title: "Nueva", artist: "", lyrics: "")))
        XCTAssertNil(index.find(song: candidate(title: "Nueva", artist: "", lyrics: "corta")))
    }

    func testReturnsNothingForSongNotInLibrary() {
        let lyrics = "totalmente distinta\napenas se parece\na cualquier otra letra\ndel cancionero entero"
        XCTAssertNil(index.find(song: candidate(title: "Totalmente Nueva", artist: "Nadie", lyrics: lyrics)))
    }

    func testFindsDuplicateAddedAfterIndexWasBuilt() {
        let grown = DuplicateIndex(songs: [])
        let late = song("late", title: "Sobre Mis Pies", lyrics: stanza("el camino"))
        XCTAssertNil(grown.find(song: candidate(title: "Sobre Mis Pies", artist: "", lyrics: stanza("el camino"))))
        grown.add(late)
        let match = grown.find(song: candidate(title: "Sobre Mis Pies", artist: "", lyrics: stanza("el camino")))
        XCTAssertEqual(match?.song.id, "late")
    }

    func testReturnsTheLibraryRecordItself() {
        let match = index.find(song: candidate(title: "Corazón de Luna", artist: "Los Marcianos", lyrics: stanza("la luna")))
        XCTAssertEqual(match?.song, library[0])
    }

    // Tokens that appear in more than max(20, floor(entries * 0.05)) songs are
    // ignored when shortlisting: with 21 entries the cutoff is 20, so a word
    // present in all 21 songs shortlists nothing, even though every entry
    // shares the candidate's whole token set.
    func testExcludesTokensThatAppearInTooManySongs() {
        let words = [
            "amor", "vida", "cielo", "mar", "noche", "fuego", "viento", "sueno", "verano", "camino",
            "ciudad", "corazon", "flor", "rio", "estrella", "sombras", "voz", "tiempo", "memoria", "silencio",
        ]
        let songs = (0..<21).map { i -> Song in
            let rotated = Array(words[(i % words.count)...] + words[...(i % words.count)])
            return song("n\(i)", title: "Tema \(i)", artist: "Artista \(i)", lyrics: rotated.joined(separator: " "))
        }
        let candidate = candidate(title: "Totalmente Nueva", artist: "Nadie", lyrics: words.joined(separator: " "))
        let scaled = DuplicateIndex(songs: songs)
        XCTAssertNil(scaled.find(song: candidate))
    }

    // Between two close candidates the best lyric score wins, not the first hit.
    func testPrefersTheBestCandidateByLyricScore() {
        let words = (1...20).map { "palabra\($0)" }
        let b1 = song("b1", title: "Primera Cancion", artist: "Uno", lyrics: words[0..<19].joined(separator: " "))
        let b2 = song("b2", title: "Cancion de Amor", artist: "Dos", lyrics: words[0..<10].joined(separator: " "))
        let scaled = DuplicateIndex(songs: [b2, b1])
        let match = scaled.find(song: candidate(title: "Cancion Nueva de Amor", artist: "", lyrics: words.joined(separator: " ")))
        XCTAssertEqual(match?.reason, .similar)
        XCTAssertEqual(match?.song.id, "b1")
        XCTAssertEqual(match?.score ?? 0, 0.95, accuracy: 0.0001)
    }
}
