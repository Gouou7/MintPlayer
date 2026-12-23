import SwiftUI

struct SongsView: View {
    enum Presentation: Equatable {
        case detailedList
        case table
    }

    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings
    @Environment(\.isPlayerOverlayPresented) private var isPlayerOverlayPresented

    let title: String
    let subtitle: String?
    let description: String?
    let scopedSongs: [Song]?
    let presentation: Presentation
    let playlistId: UUID?
    let columnPreferenceScope: NativeSongTableView.ColumnPreferenceScope

    @State private var searchText = ""
    @State private var selectedSongIDs = Set<Song.ID>()
    @State private var sortOrder = [KeyPathComparator(\Song.title)]
    @State private var displayedSongs: [Song] = []
    @State private var isFolderImporterPresented = false

    init(
        title: String,
        subtitle: String? = nil,
        description: String? = nil,
        scopedSongs: [Song]? = nil,
        presentation: Presentation = .detailedList,
        playlistId: UUID? = nil,
        columnPreferenceScope: NativeSongTableView.ColumnPreferenceScope = .songs
    ) {
        self.title = title
        self.subtitle = subtitle
        self.description = description
        self.scopedSongs = scopedSongs
        self.presentation = presentation
        self.playlistId = playlistId
        self.columnPreferenceScope = columnPreferenceScope
    }

    private var sourceSongs: [Song] {
        scopedSongs ?? musicLibrary.songs
    }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 18) {
                topControls

                if displayedSongs.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    songContent
                }
            }
            .padding(.leading, 28)
            .padding(.trailing, 0)
            .padding(.top, 28)
            .padding(.bottom, 0)
        }
        .librarySearchable(isEnabled: true, text: $searchText, prompt: settings.text(.searchSongs))
        .toolbar {
            if !isPlayerOverlayPresented {
                ToolbarItem(placement: .primaryAction) {
                    SongSortButton(sortOrder: $sortOrder)
                }
            }
        }
        .fileImporter(
            isPresented: $isFolderImporterPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                musicLibrary.addLibrarySource(name: url.lastPathComponent, path: url.path)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            rebuildDisplayedSongs()
        }
        .onChange(of: sourceSongs) { _, _ in
            rebuildDisplayedSongs()
        }
        .onChange(of: searchText) { _, _ in
            rebuildDisplayedSongs()
        }
        .onChange(of: sortOrder) { _, _ in
            rebuildDisplayedSongs()
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !searchText.isEmpty {
            ContentUnavailableView(settings.text(.noMatchingSongs), systemImage: "magnifyingglass")
        } else if searchText.isEmpty && scopedSongs == nil {
            ContentUnavailableView {
                Label(emptyStateTitle, systemImage: "music.note.list")
            } description: {
                if let emptyStateDetail {
                    Text(emptyStateDetail)
                }
            } actions: {
                Button(settings.text(.addMusicFolder)) {
                    isFolderImporterPresented = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView {
                Label(emptyStateTitle, systemImage: "music.note.list")
            } description: {
                if let emptyStateDetail {
                    Text(emptyStateDetail)
                }
            }
        }
    }

    @ViewBuilder
    private var topControls: some View {
        if presentation == .detailedList, !displayedSongs.isEmpty {
            HStack(alignment: .center, spacing: 16) {
                playbackControls
                metadataHeader
            }
        } else {
            metadataHeader
        }
    }

    @ViewBuilder
    private var metadataHeader: some View {
        if subtitle != nil || (description?.isEmpty == false) {
            VStack(alignment: .leading, spacing: 4) {
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let description, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder
    private var playbackControls: some View {
        if presentation == .detailedList {
            ListPlaybackControls(
                songs: displayedSongs,
                playAction: playDisplayedSongs,
                shuffleAction: shuffleDisplayedSongs
            )
            .padding(.bottom, 2)
        }
    }

    private var emptyStateTitle: String {
        if playlistId != nil { return settings.text(.emptyPlaylist) }
        if title == settings.text(.favorites) { return settings.text(.noFavoriteSongs) }
        return settings.text(.noSongsYet)
    }

    private var emptyStateDetail: String? {
        if playlistId != nil { return settings.text(.emptyPlaylistHint) }
        if title == settings.text(.favorites) { return settings.text(.favoriteSongsHint) }
        return settings.text(.importPrompt)
    }

    @ViewBuilder
    private var songContent: some View {
        switch presentation {
        case .detailedList:
            DetailedSongList(
                songs: displayedSongs,
                columnPreferenceScope: columnPreferenceScope,
                bottomContentInset: 112,
                playlistId: playlistId,
                selectedSongIDs: $selectedSongIDs,
                sortOrder: $sortOrder
            )
        case .table:
            CustomizableSongsTable(
                songs: displayedSongs,
                columnPreferenceScope: columnPreferenceScope,
                bottomContentInset: 112,
                playlistId: playlistId,
                selectedSongIDs: $selectedSongIDs,
                sortOrder: $sortOrder
            )
        }
    }

    private func rebuildDisplayedSongs() {
        let filteredSongs: [Song]
        if searchText.isEmpty {
            filteredSongs = sourceSongs
        } else {
            filteredSongs = sourceSongs.filter { song in
                song.title.localizedCaseInsensitiveContains(searchText) ||
                    song.artist.localizedCaseInsensitiveContains(searchText) ||
                    song.album.localizedCaseInsensitiveContains(searchText) ||
                    song.displayGenre.localizedCaseInsensitiveContains(searchText)
            }
        }

        let nextDisplayedSongs = filteredSongs.sorted(using: sortOrder)
        displayedSongs = nextDisplayedSongs

        let visibleIDs = Set(nextDisplayedSongs.map(\.id))
        selectedSongIDs = selectedSongIDs.filter { visibleIDs.contains($0) }
    }

    private func playDisplayedSongs() {
        audioPlayer.play(songs: displayedSongs)
    }

    private func shuffleDisplayedSongs() {
        audioPlayer.shuffle(songs: displayedSongs)
    }
}
