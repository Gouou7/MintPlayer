import SwiftUI
import UniformTypeIdentifiers

struct SidebarView: View {
    @Binding var selection: LibrarySelection
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings

    @AppStorage(AppConfiguration.userDefaultsKey("sidebar.playlists.isExpanded"), store: AppConfiguration.sharedUserDefaults) private var isPlaylistsExpanded = true
    @AppStorage(AppConfiguration.userDefaultsKey("sidebar.folders.isExpanded"), store: AppConfiguration.sharedUserDefaults) private var isFoldersExpanded = true
    @AppStorage(AppConfiguration.userDefaultsKey("sidebar.library.order"), store: AppConfiguration.sharedUserDefaults) private var libraryOrderStorage = LibrarySidebarItem.allCases.map(\.rawValue).joined(separator: ",")

    @State private var playlistEditorDraft: PlaylistEditorDraft?
    @State private var playlistPendingDeletion: Playlist?
    @State private var folderPendingDeletion: MusicLibrarySource?
    @State private var isFolderImporterPresented = false

    var body: some View {
        VStack(spacing: 0) {
            List(selection: listSelection) {
                Section {
                    ForEach(orderedLibraryItems, id: \.self) { item in
                        SidebarRow(
                            title: item.title(language: settings.effectiveLanguage),
                            systemImage: item.systemImage
                        )
                        .tag(item.selection)
                        .moveDisabled(item == .home)
                    }
                    .onMove(perform: moveLibraryItems)
                }

                Section(isExpanded: $isPlaylistsExpanded) {
                    if !musicLibrary.favoriteSongs.isEmpty {
                        SidebarRow(
                            title: settings.text(.favorites),
                            systemImage: "heart.fill"
                        )
                        .tag(LibrarySelection.favorites)
                        .moveDisabled(true)
                    }

                    if musicLibrary.playlists.isEmpty && musicLibrary.favoriteSongs.isEmpty {
                        emptyRow(settings.text(.noPlaylists))
                    } else {
                        ForEach(musicLibrary.playlists, id: \.id) { playlist in
                            SidebarRow(
                                title: playlist.name,
                                systemImage: "music.note.list"
                            )
                            .tag(LibrarySelection.playlist(playlist.id))
                            .contextMenu {
                                Button(settings.text(.editPlaylist), systemImage: "pencil") {
                                    editPlaylist(playlist)
                                }
                                Button(settings.text(.deletePlaylist), systemImage: "trash", role: .destructive) {
                                    playlistPendingDeletion = playlist
                                }
                            }
                            .dropDestination(for: DroppedSongTransfer.self) { items, _ in
                                let songs = resolveDroppedSongs(from: items)
                                guard !songs.isEmpty else { return false }
                                return musicLibrary.addSongsToPlaylist(songs, playlistId: playlist.id) != nil
                            }
                        }
                        .onMove { source, destination in
                            musicLibrary.movePlaylists(from: source, to: destination)
                        }
                    }
                } header: {
                    sectionHeader(
                        title: settings.text(.playlists),
                        addHelp: settings.text(.newPlaylist),
                        addAction: createPlaylist
                    )
                }

                Section(isExpanded: $isFoldersExpanded) {
                    if musicLibrary.librarySources.isEmpty {
                        emptyRow(settings.text(.noFolders))
                    } else {
                        ForEach(musicLibrary.librarySources, id: \.id) { source in
                            SidebarRow(
                                title: source.name,
                                systemImage: "folder.fill"
                            )
                            .tag(LibrarySelection.folder(source.id))
                            .contextMenu {
                                Button(settings.text(.deleteFolder), systemImage: "trash", role: .destructive) {
                                    folderPendingDeletion = source
                                }
                            }
                        }
                    }
                } header: {
                    sectionHeader(
                        title: settings.text(.foldersSection),
                        isLoading: musicLibrary.isScanning,
                        addHelp: settings.text(.addMusicFolder),
                        addAction: { isFolderImporterPresented = true }
                    )
                }
            }
            .listStyle(.sidebar)

            footer
        }
        .fileImporter(
            isPresented: $isFolderImporterPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result else { return }
            importFolders(urls)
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

    private func sectionHeader(
        title: String,
        isLoading: Bool = false,
        addHelp: String,
        addAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Text(title)
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
            }
            Spacer(minLength: 8)
            Button(action: addAction) {
                Label(addHelp, systemImage: "plus")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help(addHelp)
            .accessibilityLabel(addHelp)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            SettingsLink {
                Label(settings.text(.settings), systemImage: "gearshape.fill")
                    .labelStyle(.iconOnly)
            }
            .controlSize(.large)
            .foregroundStyle(.secondary)
            .help(settings.text(.settings))

            Spacer()
        }
        .font(.system(size: 18, weight: .semibold))
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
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
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private func importFolders(_ urls: [URL]) {
        var firstAddedSourceID: UUID?
        for url in urls {
            musicLibrary.addLibrarySource(name: url.lastPathComponent, path: url.path)
            if firstAddedSourceID == nil {
                let targetPath = url.standardizedFileURL.path
                firstAddedSourceID = musicLibrary.librarySources.first {
                    URL(fileURLWithPath: $0.path).standardizedFileURL.path == targetPath
                }?.id
            }
        }
        if let firstAddedSourceID {
            selection = .folder(firstAddedSourceID)
        }
    }

    private func resolveDroppedSongs(from items: [DroppedSongTransfer]) -> [Song] {
        var ids: [Song.ID] = []
        var paths: [String] = []
        for item in items {
            ids.append(contentsOf: item.songIDs)
            paths.append(contentsOf: item.filePaths)
        }
        return musicLibrary.songs(matchingIDs: ids, paths: paths)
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
