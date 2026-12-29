import AppKit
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

                Section {
                    if isPlaylistsExpanded {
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
                    }
                } header: {
                    CollapsibleSidebarHeader(
                        title: settings.text(.playlists),
                        isExpanded: $isPlaylistsExpanded,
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
                    }
                } header: {
                    CollapsibleSidebarHeader(
                        title: settings.text(.foldersSection),
                        isExpanded: $isFoldersExpanded,
                        isLoading: musicLibrary.isScanning,
                        addHelp: settings.text(.addMusicFolder),
                        addAction: { isFolderImporterPresented = true }
                    )
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footer
            }
            .background {
                SidebarSelectionConfigurator()
                    .frame(width: 0, height: 0)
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

private struct CollapsibleSidebarHeader: View {
    let title: String
    @Binding var isExpanded: Bool
    var isLoading = false
    let addHelp: String
    let addAction: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isHovering = false

    private let addButtonWidth: CGFloat = 24
    private let chevronSlotWidth: CGFloat = 14
    private let controlHeight: CGFloat = 22
    private let controlSpacing: CGFloat = 4

    var body: some View {
        Button {
            withAnimation(reducesMotion ? nil : .snappy(duration: 0.18)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: controlSpacing) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .textCase(.none)
                    .lineLimit(1)

                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .padding(.leading, 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }

                Spacer(minLength: 8)

                // Reserve fixed trailing slots so controls never shift horizontally on hover or expand.
                Color.clear
                    .frame(width: addButtonWidth, height: controlHeight)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: chevronSlotWidth, height: controlHeight)
                    .opacity(isExpanded ? (isHovering ? 1 : 0) : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            HStack(spacing: controlSpacing) {
                Button(action: addAction) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: addButtonWidth, height: controlHeight)
                }
                .buttonStyle(
                    MintPlainIconButtonStyle(
                        inactiveForeground: .secondary,
                        hoverSize: CGSize(width: addButtonWidth, height: controlHeight)
                    )
                )
                .help(addHelp)
                .accessibilityLabel(addHelp)
                .opacity(isHovering ? 1 : 0)

                Color.clear
                    .frame(width: chevronSlotWidth, height: controlHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.secondary)
        .padding(.trailing, 10)
        .animation(reducesMotion ? nil : .easeInOut(duration: 0.14), value: isHovering)
        .animation(reducesMotion ? nil : .snappy(duration: 0.2), value: isLoading)
        .onHover { isHovering = $0 }
    }
}

private struct SidebarSelectionConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> HostView {
        HostView()
    }

    func updateNSView(_ nsView: HostView, context: Context) {
        nsView.configure()
    }

    final class HostView: NSView {
        private weak var configuredTableView: NSTableView?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configure()
            if window != nil && configuredTableView == nil {
                DispatchQueue.main.async { [weak self] in
                    self?.configure()
                }
            }
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            configure()
        }

        override func layout() {
            super.layout()
            configure()
        }

        func configure() {
            let tableView: NSTableView?
            if let existing = configuredTableView, existing.window != nil {
                tableView = existing
            } else {
                tableView = nearestSourceList()
            }
            guard let tableView else { return }
            configuredTableView = tableView

            // Refusing first responder keeps AppKit's native unemphasized neutral source-list
            // highlight instead of the accent-colored focused fill, without mutating the table
            // view during SwiftUI teardown.
            if !tableView.refusesFirstResponder {
                tableView.refusesFirstResponder = true
            }
            if let window = tableView.window, window.firstResponder === tableView {
                window.makeFirstResponder(nil)
            }
        }

        private func nearestSourceList() -> NSTableView? {
            var ancestor = superview
            while let view = ancestor {
                if view is NSSplitView {
                    break
                }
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
