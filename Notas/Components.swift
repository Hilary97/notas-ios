import SwiftUI
import NotasCore

/// Renders text with the search terms marked the way the web `Highlighted`
/// does: hits come from `splitByMatches` over the original string.
func highlighted(_ text: String, terms: [String], accent: Color) -> AttributedString {
    guard !terms.isEmpty else { return AttributedString(text) }
    var out = AttributedString()
    for segment in splitByMatches(text, terms) {
        var piece = AttributedString(segment.text)
        if segment.hit {
            piece.backgroundColor = accent.opacity(0.32)
        }
        out += piece
    }
    return out
}

/// A text button in the bottom bars: 52 px tall so the thumb finds it.
struct BarButton: View {
    let title: String
    var systemImage: String? = nil
    var showsTitle: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 18, weight: .semibold))
                }
                if showsTitle {
                    Text(title).font(.system(size: 15, weight: .semibold))
                }
            }
            .frame(minWidth: 52, minHeight: Metrics.tap)
            .padding(.horizontal, showsTitle ? 6 : 0)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }
}

/// A− / A+ stepper shared by the reader, the event panel and the list header.
struct FontControl: View {
    let value: Double
    let minValue: Double
    let maxValue: Double
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button {
                onChange(max(minValue, value - 1))
            } label: {
                Text("A−").font(.system(size: 15, weight: .semibold)).frame(width: 46, height: 48)
            }
            .disabled(value <= minValue)
            .accessibilityLabel("Texto más chico")

            Text("\(Int(value))")
                .font(.system(size: 15, weight: .medium))
                .frame(minWidth: 22)
                .foregroundStyle(.secondary)

            Button {
                onChange(min(maxValue, value + 1))
            } label: {
                Text("A+").font(.system(size: 15, weight: .semibold)).frame(width: 46, height: 48)
            }
            .disabled(value >= maxValue)
            .accessibilityLabel("Texto más grande")
        }
    }
}

/// Toast anchored above the bottom edge, with an optional Deshacer.
struct ToastView: View {
    let message: String
    let canUndo: Bool
    let onUndo: () -> Void
    let palette: Palette

    var body: some View {
        HStack(spacing: 12) {
            Text(message).font(.system(size: 15, weight: .medium))
            if canUndo {
                Button("Deshacer", action: onUndo)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(palette.bgElev2, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).stroke(palette.line))
        .foregroundStyle(palette.text)
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    }
}

/// Counts the words the way the editor footer does.
func wordCount(_ text: String) -> Int {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return 0 }
    return trimmed.split(whereSeparator: { $0.isWhitespace }).count
}

func editorFooterStatus(words: Int) -> String {
    words == 0 ? "Sin letra todavía" : "\(words) palabra\(words == 1 ? "" : "s")"
}
