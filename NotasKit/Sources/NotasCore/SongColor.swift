import Foundation

/// Which palette slot a song's edge color uses.
///
/// The slot is derived from the song id instead of stored: it never changes
/// for a song, needs no extra field in the JSON the web app shares, and a new
/// song already has an id when it is saved, so it enters the library wearing
/// its color.
public enum SongColor {
    /// Solarized Osaka edge library: eight hues, each in two shades.
    public static let slotCount = 16

    /// FNV-1a over the UTF-8 bytes of the id: stable across launches, devices
    /// and both platforms.
    public static func slot(for id: String) -> Int {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return Int(hash % UInt64(slotCount))
    }
}
