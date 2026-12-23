import SwiftUI

struct HomeView: View {
    fileprivate enum SongListDetail: Hashable {
        case recentSongs
        case mostPlayed
        case playlist(UUID)
    }

    private enum HomeRoute: Hashable {
        case songList(SongListDetail)
        case artist(ArtistSummary)
        case album(AlbumSummary)
    }

    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings
    @Environment(\.isPlayerOverlayPresented) private var isPlayerOverlayPresented

    let onNavigate: (LibrarySelection) -> Void
    let onShowLyrics: () -> Void

    @State private var path: [HomeRoute] = []
    @State private var searchText = ""
    @State private var recentSongs: [Song] = []
    @State private var displayedSongs: [Song] = []
    @State private var selectedSongIDs = Set<Song.ID>()
    @State private var sortOrder: [KeyPathComparator<Song>] = []

    @State private var albumFilter: HomeAlbumFilter = .recentlyAdded
    @State private var mostPlayedSongs: [Song] = []
    @State private var topArtists: [HomeTopArtistItem] = []
    @State private var exploreAlbums: [AlbumSummary] = []
    @State private var viewportWidth: CGFloat = 1040
    @State private var isFolderImporterPresented = false

    private let recentSongLimit = 5
    private let recentSongsDetailLimit = 200
    private let mostPlayedLimit = 25
    private let topArtistLimit = 16
    private let exploreAlbumLimit = 16
    private let pageHorizontalPadding: CGFloat = 32

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var recentPlaybackHistoryKey: [Song.ID] {
        (audioPlayer.currentSong.map { [$0.id] } ?? []) + audioPlayer.history.map(\.id)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if isSearching {
                    searchResults
                } else {
                    overview
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .librarySearchable(isEnabled: path.isEmpty, text: $searchText, prompt: settings.text(.searchSongs))
            .toolbar {
                if path.isEmpty && isSearching && !isPlayerOverlayPresented {
                    ToolbarItem(placement: .primaryAction) {
                        SongSortButton(sortOrder: $sortOrder)
                    }
                }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .songList(let detail):
                    HomeSongListDetailView(
                        detail: detail,
                        recentSongs: Array(recentSongs.prefix(recentSongsDetailLimit)),
                        mostPlayedSongs: mostPlayedSongs
                    )
                case .artist(let artist):
                    ArtistDetailView(artist: artist) { album in
                        path.append(.album(album))
                    }
                case .album(let album):
                    AlbumDetailView(album: album)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .onAppear(perform: refreshLibraryContent)
        .onChange(of: musicLibrary.songs) { _, _ in refreshLibraryContent() }
        .onChange(of: recentPlaybackHistoryKey) { _, _ in refreshLibraryContent() }
        .onChange(of: searchText) { _, _ in rebuildDisplayedSongs() }
        .onChange(of: sortOrder) { _, _ in rebuildDisplayedSongs() }
        .onChange(of: musicLibrary.playlists) { _, playlists in
            let validIDs = Set(playlists.map(\.id))
            path.removeAll {
                if case .songList(.playlist(let id)) = $0 { return !validIDs.contains(id) }
                return false
            }
        }
        .onChange(of: musicLibrary.albumSummaries) { _, albums in
            refreshDiscoverySections()
            let validIDs = Set(albums.map(\.id))
            path.removeAll {
                if case .album(let album) = $0 { return !validIDs.contains(album.id) }
                return false
            }
        }
        .onChange(of: musicLibrary.artistSummaries) { _, artists in
            refreshDiscoverySections()
            let validIDs = Set(artists.map(\.id))
            if let firstInvalidIndex = path.firstIndex(where: {
                if case .artist(let artist) = $0 { return !validIDs.contains(artist.id) }
                return false
            }) {
                path.removeSubrange(firstInvalidIndex...)
            }
        }
        .onChange(of: albumFilter) { _, _ in
            refreshExploreAlbums()
        }
    }

    private var overview: some View {
        let availableWidth = max(viewportWidth - pageHorizontalPadding * 2, 0)
        let contentWidth = HomeWidgetArea.contentWidth(for: availableWidth)
        let sideInset = max(pageHorizontalPadding, (viewportWidth - contentWidth) / 2)

        return ScrollView {
            VStack(alignment: .center, spacing: 28) {
                HomeWidgetArea(
                    sideInset: sideInset,
                    suggestedSong: recentSongs.first ?? musicLibrary.songs.first,
                    onShowLyrics: onShowLyrics
                )

                if musicLibrary.songs.isEmpty {
                    ContentUnavailableView {
                        Label(settings.text(.noSongsYet), systemImage: "house.fill")
                    } description: {
                        Text(settings.text(.importPrompt))
                    } actions: {
                        Button(settings.text(.addMusicFolder)) {
                            isFolderImporterPresented = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(width: contentWidth)
                    .frame(minHeight: 360)
                } else {
                    recentlyPlayedSection
                        .frame(width: contentWidth)

                    HomeExploreAlbumsSection(
                        filter: $albumFilter,
                        albums: exploreAlbums,
                        totalAlbumCount: musicLibrary.albumSummaries.count,
                        contentWidth: contentWidth,
                        sideInset: sideInset,
                        onSelectAlbum: { path.append(.album($0)) },
                        onBrowseAllAlbums: { onNavigate(.albums) }
                    )

                    HomeTopArtistsSection(
                        items: topArtists,
                        contentWidth: contentWidth,
                        sideInset: sideInset,
                        onSelectArtist: { path.append(.artist($0)) },
                        onBrowseAllArtists: { onNavigate(.artists) }
                    )

                    HomeQuickPlaylistsSection(
                        mostPlayedSongs: mostPlayedSongs,
                        contentWidth: contentWidth,
                        sideInset: sideInset,
                        onSelectMostPlayed: { path.append(.songList(.mostPlayed)) },
                        onSelectPlaylist: { path.append(.songList(.playlist($0.id))) }
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 18)
            .padding(.bottom, 132)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if newWidth > 0 {
                viewportWidth = newWidth
            }
        }
    }

    private var recentlyPlayedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Text(settings.text(.recentlyPlayed))
                    .font(.title2.bold())

                Spacer(minLength: 8)

                if recentSongs.count > recentSongLimit {
                    Button {
                        path.append(.songList(.recentSongs))
                    } label: {
                        HStack(spacing: 4) {
                            Text(settings.text(.showMore))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }

            if recentSongs.isEmpty {
                ContentUnavailableView(
                    settings.text(.noRecentlyPlayed),
                    systemImage: "clock"
                )
                .frame(height: 180)
                .frame(maxWidth: .infinity)
            } else {
                DetailedSongList(
                    songs: displayedSongs,
                    columnPreferenceScope: .home,
                    isVerticalScrollEnabled: false,
                    selectedSongIDs: $selectedSongIDs,
                    sortOrder: $sortOrder
                )
                .frame(height: CGFloat(displayedSongs.count) * 60 + 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                HomeSearchPlaybackControls(songs: displayedSongs)
                Text(settings.songCount(displayedSongs.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if displayedSongs.isEmpty {
                ContentUnavailableView(settings.text(.noMatchingSongs), systemImage: "magnifyingglass")
            } else {
                DetailedSongList(
                    songs: displayedSongs,
                    columnPreferenceScope: .home,
                    bottomContentInset: 112,
                    selectedSongIDs: $selectedSongIDs,
                    sortOrder: $sortOrder
                )
            }
        }
        .padding(.leading, 28)
        .padding(.top, 28)
    }

    private func refreshLibraryContent() {
        let sessionSongs = (audioPlayer.currentSong.map { [$0] } ?? []) + audioPlayer.history
        // Combine session history with saved statistics without changing playback counting.
        let songsByID = Dictionary(uniqueKeysWithValues: musicLibrary.songs.map { ($0.id, $0) })
        let recordedSongs = musicLibrary.songs.filter { $0.lastPlayedAt != nil }.sorted {
            ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast)
        }
        var seenSongs = Set<Song.ID>()
        recentSongs = (sessionSongs + recordedSongs).compactMap { song in
            guard let currentSong = songsByID[song.id], seenSongs.insert(song.id).inserted else { return nil }
            return currentSong
        }
        mostPlayedSongs = Array(
            musicLibrary.songs
                .filter { $0.playCount > 0 }
                .sorted { lhs, rhs in
                    if lhs.playCount != rhs.playCount {
                        return lhs.playCount > rhs.playCount
                    }
                    let lhsDate = lhs.lastPlayedAt ?? .distantPast
                    let rhsDate = rhs.lastPlayedAt ?? .distantPast
                    if lhsDate != rhsDate {
                        return lhsDate > rhsDate
                    }
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                }
                .prefix(mostPlayedLimit)
        )
        refreshDiscoverySections()
        rebuildDisplayedSongs()
    }

    private func refreshDiscoverySections() {
        topArtists = Array(
            musicLibrary.artistSummaries
                .map { artist in
                    HomeTopArtistItem(artist: artist, playCount: musicLibrary.playCount(forArtist: artist))
                }
                .sorted { lhs, rhs in
                    if lhs.playCount != rhs.playCount {
                        return lhs.playCount > rhs.playCount
                    }
                    if lhs.artist.songCount != rhs.artist.songCount {
                        return lhs.artist.songCount > rhs.artist.songCount
                    }
                    return lhs.artist.name.localizedStandardCompare(rhs.artist.name) == .orderedAscending
                }
                .prefix(topArtistLimit)
        )
        refreshExploreAlbums()
    }

    private func refreshExploreAlbums() {
        let albums = musicLibrary.albumSummaries
        let sorted: [AlbumSummary]
        switch albumFilter {
        case .recentlyAdded:
            sorted = albums.sorted { lhs, rhs in
                let lhsDate = musicLibrary.latestDateAdded(forAlbum: lhs)
                let rhsDate = musicLibrary.latestDateAdded(forAlbum: rhs)
                if lhsDate != rhsDate {
                    return lhsDate > rhsDate
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        case .frequentAlbums:
            sorted = albums.sorted { lhs, rhs in
                let lhsPlays = musicLibrary.playCount(forAlbum: lhs)
                let rhsPlays = musicLibrary.playCount(forAlbum: rhs)
                if lhsPlays != rhsPlays {
                    return lhsPlays > rhsPlays
                }
                if lhs.songCount != rhs.songCount {
                    return lhs.songCount > rhs.songCount
                }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        }
        exploreAlbums = Array(sorted.prefix(exploreAlbumLimit))
    }

    private func rebuildDisplayedSongs() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let source: [Song]
        if query.isEmpty {
            source = Array(recentSongs.prefix(recentSongLimit))
        } else {
            source = musicLibrary.songs.filter {
                $0.title.localizedCaseInsensitiveContains(query)
                    || $0.artist.localizedCaseInsensitiveContains(query)
                    || $0.album.localizedCaseInsensitiveContains(query)
                    || $0.displayGenre.localizedCaseInsensitiveContains(query)
            }
        }
        displayedSongs = sortOrder.isEmpty ? source : source.sorted(using: sortOrder)
        selectedSongIDs.formIntersection(Set(displayedSongs.map(\.id)))
    }
}

private struct HomeSongListDetailView: View {
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings
    @Environment(\.isPlayerOverlayPresented) private var isPlayerOverlayPresented

    let detail: HomeView.SongListDetail
    let recentSongs: [Song]
    let mostPlayedSongs: [Song]

    @State private var searchText = ""
    @State private var sortOrder: [KeyPathComparator<Song>] = []
    @State private var selectedSongIDs = Set<Song.ID>()

    private var playlist: Playlist? {
        if case .playlist(let id) = detail {
            return musicLibrary.playlists.first { $0.id == id }
        }
        return nil
    }

    private var title: String {
        switch detail {
        case .recentSongs: return settings.text(.recentlyPlayed)
        case .mostPlayed: return settings.text(.mostPlayed)
        case .playlist: return playlist?.name ?? settings.text(.playlists)
        }
    }

    private var displayedSongs: [Song] {
        let baseSongs: [Song]
        switch detail {
        case .recentSongs: baseSongs = recentSongs
        case .mostPlayed: baseSongs = mostPlayedSongs
        case .playlist(let id): baseSongs = musicLibrary.playlists.first { $0.id == id }?.songs ?? []
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = baseSongs.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                || $0.artist.localizedCaseInsensitiveContains(query)
                || $0.album.localizedCaseInsensitiveContains(query)
                || $0.displayGenre.localizedCaseInsensitiveContains(query)
        }
        return sortOrder.isEmpty ? filtered : filtered.sorted(using: sortOrder)
    }

    var body: some View {
        let songs = displayedSongs
        VStack(alignment: .leading, spacing: 18) {
            if let description = playlist?.description, !description.isEmpty {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 16) {
                HomeSearchPlaybackControls(songs: songs)
                Text(settings.songCount(songs.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if songs.isEmpty {
                emptyState
            } else {
                DetailedSongList(
                    songs: songs,
                    columnPreferenceScope: playlist != nil ? .playlist : .home,
                    bottomContentInset: 112,
                    playlistId: playlist?.id,
                    selectedSongIDs: $selectedSongIDs,
                    sortOrder: $sortOrder
                )
            }
        }
        .padding(.leading, 28)
        .padding(.top, 28)
        .navigationTitle(title)
        .librarySearchable(isEnabled: true, text: $searchText, prompt: settings.text(.searchSongs))
        .toolbar {
            if !isPlayerOverlayPresented {
                ToolbarItem(placement: .primaryAction) {
                    SongSortButton(sortOrder: $sortOrder)
                }
            }
        }
        .onChange(of: songs) { _, updatedSongs in
            selectedSongIDs.formIntersection(Set(updatedSongs.map(\.id)))
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView(settings.text(.noMatchingSongs), systemImage: "magnifyingglass")
        } else {
            switch detail {
            case .recentSongs:
                ContentUnavailableView(settings.text(.noRecentlyPlayed), systemImage: "clock")
            case .mostPlayed:
                ContentUnavailableView(settings.text(.noSongsYet), systemImage: "flame.fill")
            case .playlist:
                ContentUnavailableView(
                    settings.text(.emptyPlaylist),
                    systemImage: "music.note.list",
                    description: Text(settings.text(.emptyPlaylistHint))
                )
            }
        }
    }
}

private struct HomeSearchPlaybackControls: View {
    @Environment(AudioPlayer.self) private var audioPlayer
    let songs: [Song]

    var body: some View {
        ListPlaybackControls(
            songs: songs,
            playAction: { audioPlayer.play(songs: songs) },
            shuffleAction: { audioPlayer.shuffle(songs: songs) }
        )
    }
}
