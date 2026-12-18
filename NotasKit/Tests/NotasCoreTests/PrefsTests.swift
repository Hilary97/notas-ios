import XCTest
@testable import NotasCore

final class PrefsTests: XCTestCase {
    func testDefaultsMatchTheWebApp() {
        let prefs = Prefs.defaults
        XCTAssertEqual(prefs.fontSize, 19)
        XCTAssertEqual(prefs.listFontSize, 18)
        XCTAssertEqual(prefs.theme, .dark)
        XCTAssertNil(prefs.lastSongID)
        XCTAssertEqual(prefs.scrollSpeed, 30)
    }

    func testDecodeFallsBackToDefaultsForMissingOrBrokenPayloads() {
        XCTAssertEqual(Prefs.decode(from: nil), .defaults)
        XCTAssertEqual(Prefs.decode(from: Data("not json".utf8)), .defaults)
        XCTAssertEqual(Prefs.decode(from: Data("[]".utf8)), .defaults)
    }

    func testDecodeClampsOutOfRangeValuesAndReadsTheme() {
        let raw = Data(#"{"fontSize":999,"listFontSize":2,"scrollSpeed":1,"theme":"light","lastSongId":"s-9"}"#.utf8)
        let prefs = Prefs.decode(from: raw)
        XCTAssertEqual(prefs.fontSize, 40)
        XCTAssertEqual(prefs.listFontSize, 14)
        XCTAssertEqual(prefs.scrollSpeed, 10)
        XCTAssertEqual(prefs.theme, .light)
        XCTAssertEqual(prefs.lastSongID, "s-9")
    }

    func testDecodeRoundsAndRejectsNonNumbers() {
        let fractional = Data(#"{"fontSize":19.6,"listFontSize":18.2,"scrollSpeed":33.5}"#.utf8)
        let rounded = Prefs.decode(from: fractional)
        XCTAssertEqual(rounded.fontSize, 20)
        XCTAssertEqual(rounded.listFontSize, 18)
        XCTAssertEqual(rounded.scrollSpeed, 34)

        let bogus = Data(#"{"fontSize":"20","theme":"neon"}"#.utf8)
        let fallback = Prefs.decode(from: bogus)
        XCTAssertEqual(fallback.fontSize, 19)
        XCTAssertEqual(fallback.theme, .dark)
    }

    func testEncodedClampsBeforeWriting() {
        var prefs = Prefs.defaults
        prefs.fontSize = 999
        prefs.scrollSpeed = 3
        let data = prefs.encoded()!
        let stored = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(stored["fontSize"] as? Double, 40)
        XCTAssertEqual(stored["scrollSpeed"] as? Double, 10)
        XCTAssertTrue(stored.keys.contains("listFontSize"))
        // An absent last song simply omits the key; decoding reads it back as nil.
        XCTAssertNil(stored["lastSongId"])
        prefs.lastSongID = "s-7"
        let withSong = try! JSONSerialization.jsonObject(with: prefs.encoded()!) as! [String: Any]
        XCTAssertEqual(withSong["lastSongId"] as? String, "s-7")
    }

    func testLoadAndSaveRoundTripThroughUserDefaults() {
        let suite = "letras.prefs.test.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        var prefs = Prefs.defaults
        prefs.theme = .light
        prefs.scrollSpeed = 45
        prefs.lastSongID = "abc"
        prefs.save(to: store)
        let loaded = Prefs.load(from: store)
        XCTAssertEqual(loaded, prefs)
        XCTAssertEqual(store.data(forKey: Prefs.storageKey)?.isEmpty, false)
    }
}
