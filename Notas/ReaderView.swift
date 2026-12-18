import SwiftUI
import NotasCore

/// The reader: title, artist, tags and the lyric at the chosen size, with the
/// bottom bar that holds Modo evento, the font stepper and the edit pencil.
struct ReaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let palette = model.palette
        Group {
            if let song = model.currentSong {
                VStack(spacing: 0) {
                    ScrollView {
                        ArticleView(song: song, terms: model.activeQuery ? termList : [])
                            .padding(.horizontal, 18)
                            .padding(.top, 12)
                            .padding(.bottom, 24)
                    }
                    .id(song.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    bottomBar(song, palette)
                }
                .background(palette.bg)
                .foregroundStyle(palette.text)
                .fullScreenCover(isPresented: Binding(
                    get: { model.eventMode },
                    set: { if !$0 { model.exitEventMode() } }
                )) {
                    EventModeView(song: song)
                        .environment(model)
                }
            } else {
                Text("Elegí una letra")
                    .foregroundStyle(palette.textDim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.bg)
            }
        }
    }

    private var termList: [String] {
        search(model.index, model.query).first?.matched ?? []
    }

    @ViewBuilder
    private func bottomBar(_ song: Song, _ palette: Palette) -> some View {
        HStack(spacing: 6) {
            Button {
                model.back()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: Metrics.tap, height: Metrics.tap)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Volver a la lista")

            HStack(spacing: 6) {
                Circle().fill(palette.ok).frame(width: 7, height: 7)
                Text("sin conexión").font(.system(size: 13)).foregroundStyle(palette.textDim)
            }
            .lineLimit(1)
            .layoutPriority(-1)

            Spacer(minLength: 0)

            Button {
                model.enterEventMode()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Modo evento").font(.system(size: 15, weight: .semibold))
                }
                .frame(minWidth: 48, minHeight: 48)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Modo evento")

            FontControl(
                value: model.prefs.fontSize,
                minValue: minFontSize,
                maxValue: maxFontSize,
                onChange: { model.setFontSize($0) }
            )

            Button {
                model.editorTarget = .existing(song)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 48, height: Metrics.tap)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Editar")
        }
        .padding(.horizontal, 8)
        .background(palette.bgElev)
        .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
    }
}

/// The lyric sheet of the normal reader (in event mode the title and tags are
/// gone and the terms are dropped).
struct ArticleView: View {
    @Environment(AppModel.self) private var model
    let song: Song
    let terms: [String]

    var body: some View {
        let palette = model.palette
        VStack(alignment: .leading, spacing: 10) {
            Text(highlighted(song.title, terms: terms, accent: palette.accent))
                .font(.system(size: 26, weight: .bold))
            if !song.artist.isEmpty {
                Text(highlighted(song.artist, terms: terms, accent: palette.accent))
                    .font(.system(size: 17))
                    .foregroundStyle(palette.textDim)
            }
            if !song.tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(song.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(palette.bgElev2, in: Capsule())
                            .overlay(Capsule().stroke(palette.line))
                    }
                }
            }
            Text(highlighted(song.lyrics, terms: terms, accent: palette.accent))
                .font(.system(size: CGFloat(model.prefs.fontSize)))
                .lineSpacing(4)
                .textSelection(.enabled)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
