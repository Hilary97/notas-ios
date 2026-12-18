import SwiftUI
import NotasCore

/// The editor: the lyric first at the reader's own type size, with the song
/// data folded behind "Editar datos" and drafts kept locally while typing.
struct EditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let target: EditorTarget

    @State private var draft: SongDraft
    @State private var dataOpen: Bool
    @State private var errorMessage: String?
    @State private var confirmDelete = false
    @State private var addingTag = false
    @State private var newTag = ""
    @State private var savedOnce = false

    init(target: EditorTarget) {
        self.target = target
        let song: Song? = {
            if case .existing(let song) = target { return song }
            return nil
        }()
        var initial = SongDraft(
            id: song?.id,
            title: song?.title ?? "",
            artist: song?.artist ?? "",
            lyrics: song?.lyrics ?? "",
            tags: song?.tags ?? []
        )
        // A stored draft wins over the saved fields, like the web editor.
        if let stored = loadEditorDraft(editorDraftKey(song?.id), in: DefaultsDraftStore()) {
            initial.title = stored.title
            initial.artist = stored.artist
            initial.lyrics = stored.lyrics
            initial.tags = stored.tags
        }
        _draft = State(initialValue: initial)
        _dataOpen = State(initialValue: song == nil)
    }

    private var savedSong: Song? {
        if case .existing(let song) = target { return song }
        return nil
    }

    private var dirty: Bool {
        isEditorDirty(draft, saved: savedSong)
    }

    var body: some View {
        let palette = model.palette
        let words = wordCount(draft.lyrics)

        VStack(spacing: 0) {
            topBar(palette)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    dataPanel(palette)
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.danger)
                    }
                    TextEditor(text: Binding(
                        get: { draft.lyrics },
                        set: { draft.lyrics = $0; syncDraft() }
                    ))
                    .font(.system(size: CGFloat(model.prefs.fontSize)))
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 340)
                    .overlay(alignment: .topLeading) {
                        if draft.lyrics.isEmpty {
                            Text("La letra…")
                                .font(.system(size: CGFloat(model.prefs.fontSize)))
                                .foregroundStyle(palette.textFaint)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            footer(words, palette)
        }
        .background(palette.bg)
        .foregroundStyle(palette.text)
        .confirmationDialog(
            savedSong.map { "¿Borrar “\($0.title)”? No se puede deshacer." } ?? "",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Borrar letra", role: .destructive) {
                if let song = savedSong {
                    model.delete(song)
                    dismiss()
                }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func topBar(_ palette: Palette) -> some View {
        HStack {
            Button("Cancelar") { dismiss() }
                .frame(minHeight: Metrics.tap)
            Spacer()
            Button("Guardar") { save() }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(minHeight: Metrics.tap)
        }
        .padding(.horizontal, 16)
        .background(palette.bgElev)
        .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
    }

    @ViewBuilder
    private func dataPanel(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                dataOpen.toggle()
            } label: {
                HStack {
                    Text("Editar datos")
                        .font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Text(summary)
                        .font(.system(size: 14))
                        .foregroundStyle(palette.textDim)
                        .lineLimit(1)
                    Image(systemName: dataOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.textDim)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if dataOpen {
                TextField("Título", text: Binding(
                    get: { draft.title },
                    set: { draft.title = $0; syncDraft() }
                ))
                .font(.system(size: 17, weight: .semibold))
                .textFieldStyle(.plain)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }

                TextField("Artista", text: Binding(
                    get: { draft.artist },
                    set: { draft.artist = $0; syncDraft() }
                ))
                .font(.system(size: 16))
                .textFieldStyle(.plain)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }

                tagEditor(palette)

                if savedSong != nil {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Text("Borrar letra")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .padding(.top, 6)
                }
            }
        }
        .padding(12)
        .background(palette.bgElev, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).stroke(palette.line))
    }

    private var summary: String {
        let title = draft.title.isEmpty ? "Sin título" : draft.title
        let artist = draft.artist.isEmpty ? "Sin artista" : draft.artist
        let tags = draft.tags.isEmpty ? "Sin etiquetas" : draft.tags.joined(separator: ", ")
        return "\(title) · \(artist) · \(tags)"
    }

    @ViewBuilder
    private func tagEditor(_ palette: Palette) -> some View {
        let suggestions = draft.tags + model.allTags.filter { !draft.tags.contains($0) }
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions, id: \.self) { tag in
                        let active = draft.tags.contains(tag)
                        Button {
                            toggleTag(tag)
                        } label: {
                            Text(tag)
                                .font(.system(size: 14, weight: .medium))
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .background(active ? palette.accentSoft : palette.bgElev2, in: Capsule())
                                .overlay(Capsule().stroke(active ? palette.accent : palette.line))
                        }
                        .foregroundStyle(active ? palette.accent : palette.text)
                    }
                    Button {
                        addingTag = true
                    } label: {
                        Text("+ Nueva")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                    }
                }
            }
            if addingTag {
                HStack(spacing: 8) {
                    TextField("Nueva etiqueta", text: $newTag)
                        .font(.system(size: 16))
                        .textFieldStyle(.plain)
                        .onSubmit { commitNewTag() }
                    Button("Agregar") { commitNewTag() }
                        .font(.system(size: 15, weight: .semibold))
                    Button("Cancelar") { addingTag = false; newTag = "" }
                        .font(.system(size: 15))
                        .foregroundStyle(palette.textDim)
                }
            }
        }
    }

    @ViewBuilder
    private func footer(_ words: Int, _ palette: Palette) -> some View {
        HStack {
            Text(editorFooterStatus(words: words))
                .font(.system(size: 14))
                .foregroundStyle(palette.textDim)
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(dirty ? palette.ok : palette.textFaint)
                    .frame(width: 7, height: 7)
                Text(dirty ? "Borrador guardado" : "Sin cambios")
                    .font(.system(size: 14))
                    .foregroundStyle(palette.textDim)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.bgElev)
        .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
    }

    // MARK: Actions

    private func toggleTag(_ tag: String) {
        if let index = draft.tags.firstIndex(of: tag) {
            draft.tags.remove(at: index)
        } else {
            draft.tags.append(tag)
        }
        syncDraft()
    }

    private func commitNewTag() {
        let tag = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { addingTag = false; newTag = ""; return }
        if !draft.tags.contains(tag) { draft.tags.append(tag) }
        newTag = ""
        addingTag = false
        syncDraft()
    }

    /// Every change keeps the local draft in step: dirty stores it, clean clears it.
    private func syncDraft() {
        let key = editorDraftKey(draft.id)
        if dirty {
            saveEditorDraft(key, EditorDraft(title: draft.title, artist: draft.artist, tags: draft.tags, lyrics: draft.lyrics), in: model.draftStore)
        } else {
            clearEditorDraft(key, in: model.draftStore)
        }
    }

    private func save() {
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorMessage = "La letra necesita un título."
            dataOpen = true
            return
        }
        errorMessage = nil
        do {
            try model.save(draft)
            savedOnce = true
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
