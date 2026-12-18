import SwiftUI
import NotasCore

/// Design tokens carried over from the web app's `src/styles.css` so the native
/// screens read the same in both themes.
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
    let danger: Color
    let ok: Color

    static let dark = Palette(
        bg: Color(hex: 0x0D0F13),
        bgElev: Color(hex: 0x14171D),
        bgElev2: Color(hex: 0x1B1F27),
        line: Color(hex: 0x262B35),
        text: Color(hex: 0xE7E9F0),
        textDim: Color(hex: 0x9AA2B4),
        textFaint: Color(hex: 0x6B7385),
        accent: Color(hex: 0x7C8CF8),
        accentSoft: Color(hex: 0x7C8CF8).opacity(0.16),
        danger: Color(hex: 0xF0708A),
        ok: Color(hex: 0x63D2A4)
    )

    static let light = Palette(
        bg: Color(hex: 0xF7F7FA),
        bgElev: Color(hex: 0xFFFFFF),
        bgElev2: Color(hex: 0xEEF0F5),
        line: Color(hex: 0xDCDFE8),
        text: Color(hex: 0x191C24),
        textDim: Color(hex: 0x545B6C),
        textFaint: Color(hex: 0x7B8293),
        accent: Color(hex: 0x4552C8),
        accentSoft: Color(hex: 0x4552C8).opacity(0.12),
        danger: Color(hex: 0xF0708A),
        ok: Color(hex: 0x63D2A4)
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
    static let radius: CGFloat = 12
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
