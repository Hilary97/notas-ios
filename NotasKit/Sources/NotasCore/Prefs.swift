import Foundation

public enum Theme: String, Codable, Sendable {
    case dark
    case light
}

public struct Prefs: Codable, Equatable, Sendable {
    public var fontSize: Double
    public var listFontSize: Double
    public var theme: Theme
    public var lastSongID: String?
    public var scrollSpeed: Double

    enum CodingKeys: String, CodingKey {
        case fontSize, listFontSize, theme, scrollSpeed
        case lastSongID = "lastSongId"
    }
}

public let minFontSize: Double = 16
public let maxFontSize: Double = 40
public let minListFontSize: Double = 14
public let maxListFontSize: Double = 26
public let minScrollSpeed: Double = 10
public let maxScrollSpeed: Double = 120
public let scrollSpeedStep: Double = 5

public extension Prefs {
    static let defaults = Prefs(fontSize: 19, listFontSize: 18, theme: .dark, lastSongID: nil, scrollSpeed: 30)

    static let storageKey = "letras.prefs"

    static func clampSize(_ size: Double) -> Double {
        size.isFinite ? min(maxFontSize, max(minFontSize, size.rounded())) : defaults.fontSize
    }

    static func clampListSize(_ size: Double) -> Double {
        size.isFinite ? min(maxListFontSize, max(minListFontSize, size.rounded())) : defaults.listFontSize
    }

    static func clampScrollSpeed(_ speed: Double) -> Double {
        speed.isFinite ? min(maxScrollSpeed, max(minScrollSpeed, speed.rounded())) : defaults.scrollSpeed
    }

    /// Decodes whatever was stored, falling back to defaults per field and
    /// clamping the numeric ones, exactly like the web `loadPrefs`.
    static func decode(from raw: Data?) -> Prefs {
        guard let raw, let object = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            return .defaults
        }
        let size = (object["fontSize"] as? NSNumber)?.doubleValue
        let list = (object["listFontSize"] as? NSNumber)?.doubleValue
        let speed = (object["scrollSpeed"] as? NSNumber)?.doubleValue
        return Prefs(
            fontSize: Prefs.clampSize(size ?? defaults.fontSize),
            listFontSize: Prefs.clampListSize(list ?? defaults.listFontSize),
            theme: (object["theme"] as? String) == "light" ? .light : .dark,
            lastSongID: object["lastSongId"] as? String,
            scrollSpeed: Prefs.clampScrollSpeed(speed ?? defaults.scrollSpeed)
        )
    }

    /// JSON form with the clamped numbers, ready to store.
    func encoded() -> Data? {
        let clamped = Prefs(
            fontSize: Prefs.clampSize(fontSize),
            listFontSize: Prefs.clampListSize(listFontSize),
            theme: theme,
            lastSongID: lastSongID,
            scrollSpeed: Prefs.clampScrollSpeed(scrollSpeed)
        )
        return try? JSONEncoder().encode(clamped)
    }

    static func load(from defaults: UserDefaults = .standard) -> Prefs {
        Prefs.decode(from: defaults.data(forKey: storageKey))
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = encoded() else { return }
        defaults.set(data, forKey: Prefs.storageKey)
    }
}
