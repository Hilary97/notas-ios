import SwiftUI
import UniformTypeIdentifiers
import NotasCore

/// The import dialog, ported from the web `src/components/ImportDialog.tsx`:
/// paste a lyrics page or a JSON backup, or pick Znote/HTML/backup files (or a
/// whole notebook folder, so the folder tag reaches every lyric), review the
/// candidates with duplicates pre-unchecked, and merge the checked ones into
/// the library.
struct ImportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var candidates: [Candidate]? = nil
    @State private var strategy = ""
    @State private var pasted = ""
    @State private var error: String? = nil
    @State private var busy = false
    @State private var manualTag = ""
    @State private var showFiles = false
    @State private var showFolder = false

    /// One preview row: a lyric or a backup song plus the review state.
    struct Candidate: Identifiable {
        let id: Int
        let title: String
        let artist: String
        let lyrics: String
        let tag: String?
        var include: Bool
        let duplicate: Bool
        let duplicateNote: String?
        /// A backup candidate: it bypasses duplicate detection and imports as
        /// is, merging by id with the copy that wins by `updatedAt`.
        let existing: Song?
    }

    private var selectedCount: Int {
        candidates?.filter(\.include).count ?? 0
    }

    private var duplicateCount: Int {
        candidates?.filter(\.duplicate).count ?? 0
    }

    var body: some View {
        let palette = model.palette
        VStack(spacing: 0) {
            header(palette)
            Rectangle().fill(palette.line).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if candidates == nil {
                        pickers(palette)
                        pasteField(palette)
                    } else {
                        preview(palette)
                    }
                    if let error {
                        Text(error)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.danger)
                    }
                }
                .padding(16)
                .padding(.bottom, 8)
            }
            Rectangle().fill(palette.line).frame(height: 1)
            footer(palette)
        }
        .background(palette.bg)
        .foregroundStyle(palette.text)
        .fileImporter(
            isPresented: $showFiles,
            allowedContentTypes: importTypes,
            allowsMultipleSelection: true
        ) { result in
            load(result, folder: false)
        }
        .fileImporter(
            isPresented: $showFolder,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: true
        ) { result in
            load(result, folder: true)
        }
    }

    // MARK: Header and footer

    @ViewBuilder
    private func header(_ palette: Palette) -> some View {
        HStack(spacing: 12) {
            Text("Importar letras")
                .font(.system(size: 19, weight: .bold))
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: Metrics.smallTap, height: Metrics.smallTap)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Cerrar")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: Metrics.smallTap + 8)
        .background(palette.bgElev)
    }

    @ViewBuilder
    private func footer(_ palette: Palette) -> some View {
        HStack(spacing: 10) {
            if candidates != nil {
                Button("Elegir otros archivos") {
                    reset()
                }
                .disabled(busy)
            }
            Spacer()
            Button("Cancelar") {
                dismiss()
            }
            .disabled(busy)
            Button {
                runImport()
            } label: {
                Text(busy ? "Importando…" : "Importar \(selectedCount)")
                    .font(.system(size: 16, weight: .semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                    .foregroundStyle(palette.accentInk)
            }
            .disabled(busy || selectedCount == 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.bgElev)
    }

    // MARK: Empty state: pickers and paste box

    @ViewBuilder
    private func pickers(_ palette: Palette) -> some View {
        VStack(spacing: 10) {
            Text("Arrastrá tus archivos: cuadernos Znote (.znote), HTML o un backup JSON")
                .font(.system(size: 15))
                .foregroundStyle(palette.textDim)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button {
                    showFiles = true
                } label: {
                    Label("Elegir archivos", systemImage: "doc.on.doc")
                        .font(.system(size: 16, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(palette.bgElev2, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).stroke(palette.line))
                }
                .accessibilityLabel("Archivos a importar")

                Button {
                    showFolder = true
                } label: {
                    Label("Elegir carpeta", systemImage: "folder")
                        .font(.system(size: 16, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(palette.bgElev2, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).stroke(palette.line))
                }
                .accessibilityLabel("Carpeta a importar")
            }
            Text("Podés elegir varios cuadernos de una vez, o la carpeta entera del cuaderno para etiquetarlos solos.")
                .font(.system(size: 13))
                .foregroundStyle(palette.textFaint)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(palette.bgElev, in: RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous).stroke(palette.line))
    }

    @ViewBuilder
    private func pasteField(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("O pegá el contenido acá")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.textDim)
            TextEditor(text: Binding(
                get: { pasted },
                set: { pasted = $0 }
            ))
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .frame(minHeight: 140)
            .padding(8)
            .background(palette.bgElev, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).stroke(palette.line))
            .overlay(alignment: .topLeading) {
                if pasted.isEmpty {
                    Text("<html>…</html> o el JSON del backup")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textFaint)
                        .padding(.top, 16)
                        .padding(.leading, 14)
                        .allowsHitTesting(false)
                }
            }
            HStack {
                Spacer()
                Button("Analizar") {
                    analyzeText()
                }
                .font(.system(size: 16, weight: .semibold))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
                .foregroundStyle(palette.accent)
                .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    // MARK: Review state

    @ViewBuilder
    private func preview(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(summaryLine)
                .font(.system(size: 13))
                .foregroundStyle(palette.textDim)
            VStack(alignment: .leading, spacing: 6) {
                Text("Etiqueta de cuaderno")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textDim)
                TextField(
                    "Misa, Mis Melodias…  (se aplica a las letras sin cuaderno detectado)",
                    text: Binding(
                        get: { manualTag },
                        set: { manualTag = $0 }
                    )
                )
                .font(.system(size: 16))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: 1) }
            }
            VStack(spacing: 0) {
                ForEach(candidates ?? []) { candidate in
                    row(candidate, palette)
                    Rectangle().fill(palette.line).frame(height: 1)
                }
            }
            .background(palette.bgElev, in: RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous).stroke(palette.line))
        }
    }

    @ViewBuilder
    private func row(_ candidate: Candidate, _ palette: Palette) -> some View {
        Toggle(isOn: Binding(
            get: { candidate.include },
            set: { newValue in
                if let candidates, let at = candidates.firstIndex(where: { $0.id == candidate.id }) {
                    self.candidates?[at].include = newValue
                }
            }
        )) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(candidate.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(candidate.duplicate ? palette.danger : palette.text)
                        if !candidate.artist.isEmpty {
                            Text(" · \(candidate.artist)")
                                .font(.system(size: 15))
                                .foregroundStyle(palette.textDim)
                                .lineLimit(1)
                        }
                        if let tag = candidate.tag {
                            Text(tag)
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(palette.accentSoft, in: Capsule())
                                .foregroundStyle(palette.accent)
                        }
                    }
                    if let note = candidate.duplicateNote {
                        Text(note)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.danger)
                    }
                    Text(candidate.lyricsPreview)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textFaint)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .tint(candidate.duplicate ? palette.danger : palette.accent)
    }

    /// `Detectado: {strategy} · {n} para importar` and, when any candidate
    /// collides with the library, the duplicate count on top.
    private var summaryLine: String {
        var line = "Detectado: \(strategy) · \(selectedCount) para importar"
        if duplicateCount > 0 {
            line += " · \(duplicateCount) ya \(duplicateCount == 1 ? "está" : "están") en la biblioteca"
        }
        return line
    }

    // MARK: Analysis

    private func duplicateLabel(_ match: DuplicateMatch) -> String {
        switch match.reason {
        case .title: return "ya está: “\(match.song.title)”"
        case .lyrics: return "misma letra que “\(match.song.title)”"
        case .similar: return "muy parecida a “\(match.song.title)” (\(Int((match.score * 100).rounded()))% igual)"
        }
    }

    /// Builds the preview rows: one duplicate index over the library for the
    /// whole review, which grows as candidates are accepted so a note that
    /// repeats inside the same batch is caught too. Backup candidates bypass
    /// detection and import as is.
    private func buildCandidates(lyrics: [TaggedLyrics], backups: [Song]) -> [Candidate] {
        let index = DuplicateIndex(songs: model.songs)
        var out: [Candidate] = []
        for lyric in lyrics {
            let song = emptySong(SongDraft(title: lyric.title, artist: lyric.artist, lyrics: lyric.lyrics))
            let match = index.find(song: song)
            let accepted = match == nil
            if accepted { index.add(song) }
            out.append(Candidate(
                id: out.count,
                title: lyric.title,
                artist: lyric.artist,
                lyrics: lyric.lyrics,
                tag: lyric.tag,
                include: accepted,
                duplicate: !accepted,
                duplicateNote: match.map(duplicateLabel),
                existing: nil
            ))
        }
        for song in backups {
            out.append(Candidate(
                id: out.count,
                title: song.title,
                artist: song.artist,
                lyrics: song.lyrics,
                tag: nil,
                include: true,
                duplicate: false,
                duplicateNote: nil,
                existing: song
            ))
        }
        return out
    }

    private func analyzeText() {
        error = nil
        let trimmed = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            error = "No hay contenido para importar."
            return
        }
        if trimmed.hasPrefix("{") {
            do {
                let parsed = try parseBackup(trimmed)
                if parsed.songs.isEmpty {
                    error = "El backup no tiene letras que se puedan leer."
                    return
                }
                strategy = parsed.skipped > 0 ? "backup JSON · \(parsed.skipped) entradas ilegibles" : "backup JSON"
                candidates = buildCandidates(lyrics: [], backups: parsed.songs)
            } catch {
                self.error = error.localizedDescription
            }
            return
        }
        let parsed = parseSongHtml(trimmed)
        if parsed.songs.isEmpty {
            error = "No encontré letras en ese HTML. Probá pegando el texto o revisá cómo está armado el archivo."
            return
        }
        strategy = parsed.strategy
        candidates = buildCandidates(lyrics: parsed.songs.map { TaggedLyrics(song: $0) }, backups: [])
    }

    private func analyzeFiles(_ files: [ImportFile]) {
        guard !files.isEmpty else { return }
        busy = true
        error = nil

        let result = readImportFiles(files)
        busy = false

        if result.lyrics.isEmpty && result.backups.isEmpty {
            error = result.problems.first ?? "No encontré letras en esos archivos."
            return
        }

        var parts: [String] = []
        if !result.notes.isEmpty { parts.append(result.notes.joined(separator: " + ")) }
        parts.append("\(files.count) archivo\(files.count == 1 ? "" : "s")")
        if !result.notebooks.isEmpty { parts.append("cuadernos: \(result.notebooks.joined(separator: ", "))") }
        strategy = parts.joined(separator: " · ")
        candidates = buildCandidates(lyrics: result.lyrics, backups: result.backups)
        if result.notebooks.count == 1 { manualTag = result.notebooks[0] }
        if !result.problems.isEmpty {
            error = "\(result.problems.count) archivo(s) sin letras: \(result.problems.prefix(3).joined(separator: " · "))"
        }
    }

    // MARK: File picking

    private var importTypes: [UTType] {
        [.html, .json, UTType(filenameExtension: "znote"), UTType(filenameExtension: "znel")].compactMap { $0 }
    }

    private func load(_ result: Result<[URL], Error>, folder: Bool) {
        guard case .success(let urls) = result else { return }
        var files: [ImportFile] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if folder {
                files.append(contentsOf: folderContents(url))
            } else if let data = try? Data(contentsOf: url) {
                // Picked one by one there is no folder to tag from: the name
                // alone is the relative path, like the web's files.
                files.append(ImportFile(name: url.lastPathComponent, data: data, relativePath: url.lastPathComponent))
            }
        }
        analyzeFiles(files)
    }

    /// Every regular file inside the picked folder, with its path relative to
    /// the folder root so the notebook folder tag (`meta.json` in the parent
    /// folder) matches the way the web's `webkitRelativePath` does.
    private func folderContents(_ root: URL) -> [ImportFile] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        ) else { return [] }
        var out: [ImportFile] = []
        while let url = enumerator.nextObject() as? URL {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue } // .DS_Store and friends are noise
            let regular = (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile ?? false
            guard regular else { continue }
            guard let data = try? Data(contentsOf: url) else { continue }
            let basePath = root.path
            let filePath = url.path
            let relativePath = filePath.hasPrefix(basePath + "/")
                ? String(filePath.dropFirst(basePath.count + 1))
                : name
            out.append(ImportFile(name: name, data: data, relativePath: relativePath))
        }
        return out
    }

    // MARK: Import

    private func runImport() {
        guard !busy, let candidates else { return }
        busy = true
        error = nil

        let fallbackTags = manualTag
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let songs = candidates.filter(\.include).map { candidate -> Song in
            if let existing = candidate.existing { return existing }
            // The manual tag applies only to lyrics without a detected one.
            let tags = candidate.tag.map { [$0] } ?? fallbackTags
            return emptySong(
                SongDraft(title: candidate.title, artist: candidate.artist, lyrics: candidate.lyrics, tags: tags),
                now: Date().timeIntervalSince1970 * 1000
            )
        }
        let result = songs.isEmpty ? MergeResult() : model.merge(songs)

        dismiss()
        let total = result.added + result.updated
        model.showToast(total == 0
            ? "No había nada nuevo para importar"
            : "\(total) letra\(total == 1 ? "" : "s") importada\(total == 1 ? "" : "s")")
    }

    /// Back to the pick state, keeping the manual tag (the web keeps it too).
    private func reset() {
        candidates = nil
        strategy = ""
        error = nil
    }
}

extension ImportView.Candidate {
    /// First 90 characters, newlines made visible, like the web preview.
    var lyricsPreview: String {
        let collapsed = lyrics.replacingOccurrences(of: "\n", with: " ⏎ ")
        return collapsed.count <= 90 ? collapsed : String(collapsed.prefix(90)) + "…"
    }
}
