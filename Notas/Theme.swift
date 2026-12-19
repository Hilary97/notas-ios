import SwiftUI
import NotasCore

/// Design tokens for the Solarized Osaka theme (craftzdog's palette, HSL
/// converted to sRGB): the dark base04 navy-teal with cyan accents, and its
/// warm light counterpart over base3 cream.
struct Palette {
    let bg: Color
    let bgElev: Color
    let bgElev2: Color
    let line: Color
    let text: Color
    let textDim: Color
    let textFaint: Color
    let accent: Color
    let accentSoft: Color
    /// Glyph and label color that sits on top of `accent` fills.
    let accentInk: Color
    let danger: Color
    let ok: Color
    /// The sixteen edge colors a song can wear, one per `SongColor` slot.
    let songEdges: [Color]

    /// Edge color for one song: fixed for the id, random-looking across the
    /// library, assigned the moment the song gets its id.
    func edge(for songID: String) -> Color {
        songEdges[SongColor.slot(for: songID)]
    }

    static let dark = Palette(
        bg: Color(hex: 0x00141A),
        bgElev: Color(hex: 0x002D38),
        bgElev2: Color(hex: 0x00222C),
        line: Color(hex: 0x073541),
        text: Color(hex: 0xADB8B8),
        textDim: Color(hex: 0x9FABAD),
        textFaint: Color(hex: 0x829394),
        accent: Color(hex: 0x2AA298),
        accentSoft: Color(hex: 0x2AA298).opacity(0.16),
        accentInk: Color(hex: 0x00141A),
        danger: Color(hex: 0xFD6D6B),
        ok: Color(hex: 0x859900),
        songEdges: [
            Color(hex: 0x2AA298), // cyan
            Color(hex: 0x278BD3), // blue
            Color(hex: 0x6D72C5), // violet
            Color(hex: 0xD33682), // magenta
            Color(hex: 0xFFBF00), // yellow
            Color(hex: 0x859900), // green
            Color(hex: 0xCA4C16), // orange
            Color(hex: 0xDC312E), // red
            Color(hex: 0x2BEEDE), // cyan 300
            Color(hex: 0x47ADF5), // blue 300
            Color(hex: 0x9CA0ED), // violet 300
            Color(hex: 0xF962AB), // magenta 200
            Color(hex: 0xFFD54D), // yellow 200
            Color(hex: 0xB7FA00), // green 300
            Color(hex: 0xFC723B), // orange 200
            Color(hex: 0xF65351)  // red 300
        ]
    )

    static let light = Palette(
        bg: Color(hex: 0xFDF6E2),
        bgElev: Color(hex: 0xFFFFFF),
        bgElev2: Color(hex: 0xEDE7D4),
        line: Color(hex: 0x8F8770),
        text: Color(hex: 0x3E5155),
        textDim: Color(hex: 0x4E6368),
        textFaint: Color(hex: 0x586E74),
        accent: Color(hex: 0x1B5F96),
        accentSoft: Color(hex: 0x1B5F96).opacity(0.12),
        accentInk: Color(hex: 0xFFFFFF),
        danger: Color(hex: 0xB7221F),
        ok: Color(hex: 0x586600),
        songEdges: [
            Color(hex: 0x1A6365), // cyan 700
            Color(hex: 0x1B6498), // blue 700
            Color(hex: 0x494EB6), // violet 700
            Color(hex: 0xB02769), // magenta 700
            Color(hex: 0x664D00), // yellow 700
            Color(hex: 0x586600), // green 700
            Color(hex: 0xA23C11), // orange 700
            Color(hex: 0xB7221F), // red 700
            Color(hex: 0x238682), // cyan 600
            Color(hex: 0x2078B6), // blue 600
            Color(hex: 0x5B60BE), // violet 600
            Color(hex: 0x821C4D), // magenta 800
            Color(hex: 0x8F6B00), // yellow 600
            Color(hex: 0x6F8000), // green 600
            Color(hex: 0xB84514), // orange 600
            Color(hex: 0xCD2623)  // red 600
        ]
    )

    static func of(_ theme: Theme) -> Palette {
        theme == .light ? .light : .dark
    }
}

/// Event mode drops everything that is not the lyric: white on pure black in
/// both themes, so OLED panels show a single sheet.
enum Stage {
    static let bg = Color.black
    static let text = Color.white
}

enum Metrics {
    static let radius: CGFloat = 8
    static let panelRadius: CGFloat = 16
    /// Bottom bar controls are 52 px tall so the thumb finds them.
    static let tap: CGFloat = 52
    static let fab: CGFloat = 58
    static let searchBar: CGFloat = 50
    static let searchField: CGFloat = 54
    static let smallTap: CGFloat = 44
    static let grid: CGFloat = 8
    static let uiFontSize: CGFloat = 16.5
    /// A finger that travels further than this is scrolling, not tapping for the controls.
    static let tapSlop: CGFloat = 8
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
