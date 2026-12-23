import AppKit
import SwiftUI

extension View {
    func dropToImport() -> some View {
        modifier(ImportDropModifier())
    }
}

private struct ImportDropModifier: ViewModifier {
    @Environment(MusicLibrary.self) private var musicLibrary

    func body(content: Content) -> some View {
        content
            .dropDestination(for: URL.self) { urls, _ in
                guard !urls.isEmpty else { return false }
                musicLibrary.importMusic(from: urls)
                return true
            }
    }
}

enum MusicFolderImporter {
    @MainActor
    static func present(for musicLibrary: MusicLibrary) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L10n.current(.add)
        panel.begin { response in
            guard response == .OK else { return }
            Task { @MainActor in
                for url in panel.urls {
                    musicLibrary.addLibrarySource(name: url.lastPathComponent, path: url.path)
                }
            }
        }
    }
}
