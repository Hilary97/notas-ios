import SwiftUI
import NotasCore

/// One column on the phone (list pushes the reader), two panes on a wide
/// screen, the way the web layout behaves.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        @Bindable var model = model
        Group {
            if sizeClass == .regular {
                HStack(spacing: 0) {
                    SongListView()
                        .frame(width: 380)
                    Rectangle().fill(model.palette.line).frame(width: 1)
                    ReaderView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                NavigationStack {
                    SongListView()
                        .navigationDestination(item: $model.selectedSongID) { _ in
                            ReaderView()
                        }
                }
            }
        }
        .background(model.palette.bg)
        .preferredColorScheme(model.prefs.theme == .light ? .light : .dark)
        .fullScreenCover(item: $model.editorTarget) { target in
            EditorView(target: target)
                .environment(model)
        }
        .fullScreenCover(isPresented: $model.showImporter) {
            ImportView()
                .environment(model)
        }
    }
}
