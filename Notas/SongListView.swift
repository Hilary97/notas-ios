import SwiftUI
import NotasCore

/// The sidebar: header, tag chips, results, bottom search bar, floating action
/// and the selection dock, in the same order the phone layout uses on the web.
struct SongListView: View {
    @Environment(AppModel.self) private var model
    @State private var searchOpen = false
    @State private var fabOpen = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var model = model
        let palette = model.palette

        VStack(spacing: 0) {
            if !searchOpen && !model.selecting {
                header(palette)
            }
            if model.selecting {
                selectionHeader(palette)
            }
            if searchOpen {
                searchField(palette)
            }
            if !model.tags.isEmpty && !model.selecting {
                tagChips(palette)
            }
            if model.activeQuery {
                Text(countLabel)
                    .font(.system(size: 14))
                    .foregroundStyle(palette.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }
            songRows(palette)
            if model.selecting {
                selectionDock(palette)
            } else if !searchOpen {
                bottomBar(palette)
            }
        }
        .background(palette.bg)
        .foregroundStyle(palette.text)
        .overlay(alignment: .bottom) {
            if model.toast != nil { toast(palette) }
        }
    }

    private var countLabel: String {
        let count = model.results.count
        return "\(count) letra\(count == 1 ? "" : "s")"
    }

    /// Mono caption under the title, the way the terminal cards read.
    private var metaLabel: String {
        "\(model.results.count) de \(model.songs.count) · solarized-osaka"
    }

    // MARK: Header

    @ViewBuilder
    private func header(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Letras")
                    .font(.system(size: 22, weight: .bold))
                Spacer()
                FontControl(
                    value: model.prefs.listFontSize,
                    minValue: minListFontSize,
                    maxValue: maxListFontSize,
                    onChange: { model.setListFontSize($0) }
                )
                Menu {
                    Button("Seleccionar") {
                        model.selecting = true
                        model.selected.removeAll()
                    }
                    Button("Exportar") { export() }
                    Button(model.prefs.theme == .light ? "Tema oscuro" : "Tema claro") {
                        model.toggleTheme()
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: Metrics.smallTap, height: Metrics.smallTap)
                }
                .accessibilityLabel("Más")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            Text(metaLabel)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(palette.textFaint)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
        }
    }

    @ViewBuilder
    private func selectionHeader(_ palette: Palette) -> some View {
        HStack(spacing: 12) {
            Text("\(model.selected.count) seleccionada\(model.selected.count == 1 ? "" : "s")")
                .font(.system(size: 17, weight: .semibold))
            Spacer()
            Button("Todas") { model.selected = Set(model.results.map(\.song.id)) }
            Button("Cancelar") {
                model.selecting = false
                model.selected.removeAll()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: Search

    @ViewBuilder
    private func searchField(_ palette: Palette) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                TextField("Buscar en las letras…", text: Bindable(model).query)
                    .focused($searchFocused)
                    .font(.system(size: 17))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !model.query.isEmpty {
                    Button {
                        model.query = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: Metrics.smallTap, height: Metrics.smallTap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Limpiar búsqueda")
                }
            }
            .padding(.leading, 14)
            .frame(minHeight: Metrics.searchField)
            .background(palette.bgElev, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).stroke(palette.line))

            Button("Cancelar") {
                closeSearch()
            }
            .font(.system(size: 16))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onAppear { searchFocused = true }
    }

    private func closeSearch() {
        searchFocused = false
        searchOpen = false
    }

    @ViewBuilder
    private func tagChips(_ palette: Palette) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.tags, id: \.self) { tag in
                    let active = model.tagFilter == tag
                    Button {
                        model.toggleTag(tag)
                    } label: {
                        Text(tag)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .tracking(0.4)
                            .textCase(.uppercase)
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .background(
                                active ? palette.accentSoft : palette.bgElev2,
                                in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                                    .stroke(active ? palette.accent : palette.line)
                            )
                    }
                    .foregroundStyle(active ? palette.accent : palette.textDim)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func songRows(_ palette: Palette) -> some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if model.results.isEmpty && model.songs.isEmpty {
                    VStack(spacing: 8) {
                        Text("Todavía no hay letras").font(.system(size: 18, weight: .semibold))
                        Text("Tocá + para crear una o importar tus cuadernos.")
                            .font(.system(size: 15))
                            .foregroundStyle(palette.textDim)
                            .multilineTextAlignment(.center)
                    }
                    .padding(32)
                } else if model.results.isEmpty {
                    Text("No encontré letras con eso.")
                        .foregroundStyle(palette.textDim)
                        .padding(32)
                }
                ForEach(model.results, id: \.song.id) { hit in
                    row(hit, palette)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func row(_ hit: SearchHit, _ palette: Palette) -> some View {
        let song = hit.song
        let marked = model.selecting && model.selected.contains(song.id)
        let edge = palette.edge(for: song.id)
        Button {
            if model.selecting {
                if marked { model.selected.remove(song.id) } else { model.selected.insert(song.id) }
            } else {
                searchFocused = false
                searchOpen = false
                model.open(song)
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                if model.selecting {
                    Image(systemName: marked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(marked ? palette.accent : palette.textFaint)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(song.title)
                        .font(.system(size: model.prefs.listFontSize, weight: .semibold))
                        .foregroundStyle(palette.text)
                        .padding(.bottom, 2)
                    if !song.artist.isEmpty {
                        Text(song.artist)
                            .font(.system(size: 14))
                            .foregroundStyle(palette.textDim)
                    }
                    if model.activeQuery {
                        Text(hit.snippet)
                            .font(.system(size: 13.5))
                            .foregroundStyle(palette.textFaint)
                            .lineLimit(2)
                            .padding(.top, 6)
                    }
                    if !song.tags.isEmpty {
                        tagRow(song.tags, edge: edge, palette: palette)
                            .padding(.top, 9)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 13)
            .padding(.leading, 18)
            .padding(.trailing, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Each lyric reads as its own card: the edge keeps the color the
            // song got from the palette (derived from its id, so it never
            // changes) and the base02 border keeps one song from running
            // into the next one.
            .background(palette.bgElev, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .overlay(alignment: .leading) {
                Rectangle().fill(edge).frame(width: 3)
            }
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .strokeBorder(marked ? palette.accent : palette.line, lineWidth: marked ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Tags as neutral mono labels; only the dot wears the song's color.
    private func tagRow(_ tags: [String], edge: Color, palette: Palette) -> some View {
        HStack(spacing: 10) {
            ForEach(tags, id: \.self) { tag in
                HStack(spacing: 5) {
                    Circle().fill(edge).frame(width: 5, height: 5)
                    Text(tag)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .tracking(0.5)
                        .textCase(.uppercase)
                        .foregroundStyle(palette.textFaint)
                }
            }
        }
    }

    // MARK: Bottom bar and FAB

    @ViewBuilder
    private func bottomBar(_ palette: Palette) -> some View {
        ZStack(alignment: .bottomTrailing) {
            HStack(spacing: 10) {
                Button {
                    searchOpen = true
                } label: {
                    HStack {
                        Text(model.query.isEmpty ? "Buscar en las letras…" : model.query)
                            .font(.system(size: 16))
                            .foregroundStyle(model.query.isEmpty ? palette.textFaint : palette.text)
                            .lineLimit(1)
                        Spacer()
                        if !model.query.isEmpty {
                            Button {
                                model.query = ""
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .frame(width: Metrics.smallTap, height: Metrics.smallTap)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Limpiar búsqueda")
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: Metrics.searchBar)
                    .background(palette.bgElev, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).stroke(palette.line))
                }
                .accessibilityLabel("Buscar en las letras…")

                // Room for the floating action that sits over this corner.
                Color.clear.frame(width: Metrics.fab + 8, height: Metrics.searchBar)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            if fabOpen {
                VStack(alignment: .trailing, spacing: 10) {
                    fabMini("Importar", systemImage: "square.and.arrow.down", palette) {
                        fabOpen = false
                        model.showImporter = true
                    }
                    fabMini("Nueva", systemImage: "plus", palette) {
                        fabOpen = false
                        model.editorTarget = .new
                    }
                }
                .padding(.trailing, 12)
                .padding(.bottom, 8 + Metrics.fab + 10)
            }

            Button {
                fabOpen.toggle()
            } label: {
                Image(systemName: fabOpen ? "xmark" : "plus")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(palette.accentInk)
                    .frame(width: Metrics.fab, height: Metrics.fab)
                    .background(palette.accent, in: Circle())
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            }
            .accessibilityLabel(fabOpen ? "Cerrar" : "Nueva o importar")
            .padding(.trailing, 12)
            .padding(.bottom, 4)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func fabMini(_ title: String, systemImage: String, _ palette: Palette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                Text(title).font(.system(size: 16, weight: .semibold))
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .foregroundStyle(palette.text)
            .background(palette.bgElev2, in: Capsule())
            .overlay(Capsule().stroke(palette.line))
        }
    }

    @ViewBuilder
    private func selectionDock(_ palette: Palette) -> some View {
        HStack(spacing: 12) {
            Button("Ninguna") { model.selected.removeAll() }
                .frame(minHeight: Metrics.tap)
            Spacer()
            Button(role: .destructive) {
                model.deleteSelected()
            } label: {
                Text("Borrar \(model.selected.count)")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .disabled(model.selected.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.bgElev)
        .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
    }

    @ViewBuilder
    private func toast(_ palette: Palette) -> some View {
        if let message = model.toast {
            ToastView(
                message: message,
                canUndo: model.canUndo,
                onUndo: { model.undoDelete() },
                palette: palette
            )
            .padding(.bottom, 96)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: Export

    private func export() {
        let json = model.exportBackup()
        let name = backupFileName()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try json.data(using: .utf8)?.write(to: url, options: .atomic)
            SharePresenter.present(url)
            model.showToast("\(model.songs.count) letra\(model.songs.count == 1 ? "" : "s") exportada\(model.songs.count == 1 ? "" : "s")")
        } catch {
            model.showToast("No pude exportar: \(error.localizedDescription)")
        }
    }
}

/// Opens the system share sheet for an exported backup file.
enum SharePresenter {
    @MainActor
    static func present(_ url: URL) {
        #if canImport(UIKit)
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .rootViewController?
            .present(controller, animated: true)
        #endif
    }
}
