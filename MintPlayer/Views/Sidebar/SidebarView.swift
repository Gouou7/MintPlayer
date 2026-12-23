import SwiftUI
import AppKit

struct SidebarView: View {
    @Binding var selection: LibrarySelection
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager

    @AppStorage(AppConfiguration.userDefaultsKey("sidebar.playlists.isExpanded"), store: AppConfiguration.sharedUserDefaults) private var isPlaylistsExpanded = true
    @AppStorage(AppConfiguration.userDefaultsKey("sidebar.folders.isExpanded"), store: AppConfiguration.sharedUserDefaults) private var isFoldersExpanded = true
    @AppStorage(AppConfiguration.userDefaultsKey("sidebar.library.order"), store: AppConfiguration.sharedUserDefaults) private var libraryOrderStorage = LibrarySidebarItem.allCases.map(\.rawValue).joined(separator: ",")
    @State private var playlistEditorDraft: PlaylistEditorDraft?
    @State private var playlistPendingDeletion: Playlist?
    @State private var folderPendingDeletion: MusicLibrarySource?

    var body: some View {
        VStack(spacing: 0) {
            List(selection: listSelection) {
                Section {
                    ForEach(orderedLibraryItems, id: \.self) { item in
                        SidebarRow(
                            title: item.title(language: settings.effectiveLanguage),
                            systemImage: item.systemImage,
                            isSelected: selection == item.selection
                        )
                        .listRowBackground(Color.clear)
                        .tag(item.selection)
                        .moveDisabled(item == .home)
                    }
                    .onMove(perform: moveLibraryItems)
                }

                Section {
                    if isPlaylistsExpanded {
                        if !musicLibrary.favoriteSongs.isEmpty {
                            SidebarRow(
                                title: settings.text(.favorites),
                                systemImage: "heart.fill",
                                isSelected: selection == .favorites
                            )
                            .listRowBackground(Color.clear)
                            .tag(LibrarySelection.favorites)
                            .moveDisabled(true)
                        }

                        if musicLibrary.playlists.isEmpty && musicLibrary.favoriteSongs.isEmpty {
                            emptyRow(settings.text(.noPlaylists))
                        } else {
                            ForEach(musicLibrary.playlists, id: \.id) { playlist in
                                SidebarRow(
                                    title: playlist.name,
                                    systemImage: "music.note.list",
                                    isSelected: selection == .playlist(playlist.id)
                                )
                                .listRowBackground(Color.clear)
                                .tag(LibrarySelection.playlist(playlist.id))
                                .overlay {
                                    SidebarContextMenu(items: [
                                        .init(title: settings.text(.editPlaylist), systemImage: "pencil") {
                                            editPlaylist(playlist)
                                        },
                                        .init(title: settings.text(.deletePlaylist), systemImage: "trash") {
                                            playlistPendingDeletion = playlist
                                        }
                                    ])
                                }
                                .background {
                                    PlaylistDropDestination(
                                        playlistId: playlist.id,
                                        musicLibrary: musicLibrary
                                    )
                                }
                                .onDrop(of: SongDragPayload.acceptedContentTypes, isTargeted: nil) { providers in
                                    SongDragPayload.loadSongs(from: providers, musicLibrary: musicLibrary) { songs in
                                        musicLibrary.addSongsToPlaylist(songs, playlistId: playlist.id)
                                    }
                                }
                            }
                            .onMove { source, destination in
                                musicLibrary.movePlaylists(from: source, to: destination)
                            }
                        }
                    }
                } header: {
                    CollapsibleSidebarHeader(
                        title: settings.text(.playlists),
                        isExpanded: $isPlaylistsExpanded,
                        addSystemImage: "plus",
                        addHelp: settings.text(.newPlaylist),
                        addAction: createPlaylist
                    )
                }

                Section {
                    if isFoldersExpanded {
                        if musicLibrary.librarySources.isEmpty {
                            emptyRow(settings.text(.noFolders))
                        } else {
                            ForEach(musicLibrary.librarySources, id: \.id) { source in
                                SidebarRow(
                                    title: source.name,
                                    systemImage: "folder.fill",
                                    isSelected: selection == .folder(source.id)
                                )
                                .listRowBackground(Color.clear)
                                .tag(LibrarySelection.folder(source.id))
                                .overlay {
                                    SidebarContextMenu(items: [
                                        .init(title: settings.text(.deleteFolder), systemImage: "trash") {
                                            folderPendingDeletion = source
                                        }
                                    ])
                                }
                            }
                        }
                    }
                } header: {
                    CollapsibleSidebarHeader(
                        title: settings.text(.foldersSection),
                        isExpanded: $isFoldersExpanded,
                        isLoading: musicLibrary.isScanning,
                        addSystemImage: "plus",
                        addHelp: settings.text(.addMusicFolder),
                        addAction: importFolder
                    )
                }
            }
            .listStyle(.sidebar)

            footer
        }
        .background {
            SidebarSelectionConfigurator()
                .frame(width: 0, height: 0)
        }
        .sheet(item: $playlistEditorDraft) { draft in
            PlaylistEditorSheet(
                draft: draft,
                onCancel: { playlistEditorDraft = nil },
                onSave: { name, description in
                    savePlaylist(draft: draft, name: name, description: description)
                }
            )
        }
        .confirmationDialog(
            settings.text(.deletePlaylistQuestion),
            isPresented: playlistDeletionConfirmationBinding,
            titleVisibility: .visible,
            presenting: playlistPendingDeletion
        ) { playlist in
            Button(settings.text(.deletePlaylist), role: .destructive) {
                deletePlaylist(playlist)
                playlistPendingDeletion = nil
            }
            Button(settings.text(.cancel), role: .cancel) {
                playlistPendingDeletion = nil
            }
        } message: { playlist in
            Text(settings.text(.deletePlaylistMessage, playlist.name))
        }
        .confirmationDialog(
            settings.text(.deleteFolderQuestion),
            isPresented: folderDeletionConfirmationBinding,
            titleVisibility: .visible,
            presenting: folderPendingDeletion
        ) { source in
            Button(settings.text(.deleteFolder), role: .destructive) {
                deleteFolder(source)
                folderPendingDeletion = nil
            }
            Button(settings.text(.cancel), role: .cancel) {
                folderPendingDeletion = nil
            }
        } message: { source in
            Text(settings.text(.deleteFolderMessage, source.name))
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                settingsButton

                Spacer()
            }
            .font(.system(size: 18, weight: .semibold))
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var settingsButton: some View {
        SettingsLink {
            Label(settings.text(.settings), systemImage: "gearshape.fill")
                .labelStyle(.iconOnly)
        }
        .controlSize(.large)
        .foregroundStyle(.secondary)
        .help(settings.text(.settings))
    }

    private var orderedLibraryItems: [LibrarySidebarItem] {
        let storedItems = libraryOrderStorage
            .split(separator: ",")
            .compactMap { LibrarySidebarItem(rawValue: String($0)) }
        let missingItems = LibrarySidebarItem.allCases.filter { !storedItems.contains($0) }
        let movableItems = (storedItems + missingItems).filter { $0 != .home }
        return [.home] + movableItems
    }

    private var listSelection: Binding<LibrarySelection?> {
        Binding(
            get: { selection },
            set: { newSelection in
                if let newSelection {
                    selection = newSelection
                }
            }
        )
    }

    private var playlistDeletionConfirmationBinding: Binding<Bool> {
        Binding(
            get: { playlistPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    playlistPendingDeletion = nil
                }
            }
        )
    }

    private var folderDeletionConfirmationBinding: Binding<Bool> {
        Binding(
            get: { folderPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    folderPendingDeletion = nil
                }
            }
        )
    }

    private func emptyRow(_ title: String) -> some View {
        Text(title)
            .font(.headline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 36)
            .padding(.vertical, 7)
    }

    private func importFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = settings.text(.add)

        guard panel.runModal() == .OK, let url = panel.url else { return }
        musicLibrary.addLibrarySource(name: url.lastPathComponent, path: url.path)
        selection = .folder(musicLibrary.librarySources.last?.id ?? UUID())
    }

    private func createPlaylist() {
        playlistEditorDraft = .create(defaultName: settings.text(.newPlaylist))
    }

    private func moveLibraryItems(from source: IndexSet, to destination: Int) {
        let homeIndex = 0
        let filteredSource = IndexSet(source.filter { $0 != homeIndex })
        guard !filteredSource.isEmpty else { return }

        var items = orderedLibraryItems
        items.move(fromOffsets: filteredSource, toOffset: max(destination, 1))
        items.removeAll { $0 == .home }
        libraryOrderStorage = ([.home] + items).map(\.rawValue).joined(separator: ",")
    }

    private func deletePlaylist(_ playlist: Playlist) {
        musicLibrary.deletePlaylist(id: playlist.id)
        if selection == .playlist(playlist.id) {
            selection = .songs
        }
    }

    private func editPlaylist(_ playlist: Playlist) {
        playlistEditorDraft = .edit(playlist)
    }

    private func savePlaylist(draft: PlaylistEditorDraft, name: String, description: String) {
        guard !name.isEmpty else { return }

        if let playlistId = draft.playlistId {
            musicLibrary.updatePlaylist(
                id: playlistId,
                name: name,
                description: description
            )
        } else if let playlist = musicLibrary.createPlaylist(name: name, description: description) {
            selection = .playlist(playlist.id)
        }

        playlistEditorDraft = nil
    }

    private func deleteFolder(_ source: MusicLibrarySource) {
        musicLibrary.removeLibrarySource(id: source.id)
        if selection == .folder(source.id) {
            selection = .songs
        }
    }
}

private struct SidebarContextMenu: NSViewRepresentable {
    struct Item {
        let title: String
        let systemImage: String
        let action: () -> Void
    }

    let items: [Item]

    func makeNSView(context: Context) -> MenuView {
        MenuView()
    }

    func updateNSView(_ nsView: MenuView, context: Context) {
        nsView.configure(items: items)
    }

    static func dismantleNSView(_ nsView: MenuView, coordinator: ()) {
        nsView.menu = nil
    }

    final class MenuView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let isContextClick = event.type == .rightMouseDown
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            // Ordinary clicks and drag events must keep reaching the SwiftUI sidebar row.
            return isContextClick ? super.hitTest(point) : nil
        }

        func configure(items: [Item]) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for item in items {
                let menuItem = NSMenuItem(title: item.title, action: #selector(performAction(_:)), keyEquivalent: "")
                menuItem.target = self
                menuItem.representedObject = item
                menuItem.image = NSImage(systemSymbolName: item.systemImage, accessibilityDescription: item.title)
                menuItem.image?.isTemplate = true
                if #available(macOS 27.0, *) {
                    // Invoke the public property through KVC so the project also builds with the macOS 26 SDK.
                    menuItem.setValue(1, forKey: "preferredImageVisibility")
                }
                menu.addItem(menuItem)
            }
            self.menu = menu
        }

        @objc private func performAction(_ sender: NSMenuItem) {
            (sender.representedObject as? Item)?.action()
        }
    }
}

private struct SidebarSelectionConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> HostView {
        HostView()
    }

    func updateNSView(_ nsView: HostView, context: Context) {
        nsView.disableNativeSelectionHighlight()
    }

    final class HostView: NSView {
        private weak var configuredTableView: NSTableView?
        private var originalSelectionHighlightStyle: NSTableView.SelectionHighlightStyle?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            disableNativeSelectionHighlight()
        }

        override func layout() {
            super.layout()
            disableNativeSelectionHighlight()
        }

        func disableNativeSelectionHighlight() {
            guard let tableView = nearestSourceList() else { return }

            if configuredTableView !== tableView {
                // Restore only when switching lists. Changing the style during teardown reloads SwiftUI rows.
                restoreNativeSelectionHighlight()
                configuredTableView = tableView
                originalSelectionHighlightStyle = tableView.selectionHighlightStyle
            }

            // Source-list selection uses the app accent; the SwiftUI row draws the Finder-style gray state.
            if tableView.selectionHighlightStyle != .none {
                tableView.selectionHighlightStyle = .none
            }
        }

        private func restoreNativeSelectionHighlight() {
            guard let configuredTableView, let originalSelectionHighlightStyle else { return }
            configuredTableView.selectionHighlightStyle = originalSelectionHighlightStyle
            self.configuredTableView = nil
            self.originalSelectionHighlightStyle = nil
        }

        private func nearestSourceList() -> NSTableView? {
            var ancestor = superview
            while let view = ancestor {
                if let tableView = findSourceList(in: view) {
                    return tableView
                }
                ancestor = view.superview
            }
            return nil
        }

        private func findSourceList(in view: NSView) -> NSTableView? {
            if let tableView = view as? NSTableView, tableView.effectiveStyle == .sourceList {
                return tableView
            }

            for subview in view.subviews {
                if let tableView = findSourceList(in: subview) {
                    return tableView
                }
            }
            return nil
        }
    }
}
