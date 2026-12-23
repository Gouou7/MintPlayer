import SwiftUI

struct HomeView: View {
    private enum SongListDetail: Equatable {
        case recentSongs
        case mostPlayed
        case playlist(UUID)

        var toolbarID: String {
            switch self {
            case .recentSongs: return "home.recentSongs"
            case .mostPlayed: return "home.mostPlayed"
            case .playlist(let id): return "home.playlist.\(id.uuidString)"
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager

    let onNavigate: (LibrarySelection) -> Void
    let onShowLyrics: () -> Void

    @State private var searchText = ""
    @State private var activeSongListDetail: SongListDetail?
    @State private var detailSearchText = ""
    @State private var recentSongs: [Song] = []
    @State private var recentPlaybackSongs: [Song] = []
    @State private var suggestedSong: Song?
    @State private var displayedSongs: [Song] = []
    @State private var displayedDetailSongs: [Song] = []
    @State private var selectedSongIDs = Set<Song.ID>()
    @State private var detailSelectedSongIDs = Set<Song.ID>()
    @State private var sortOrder: [KeyPathComparator<Song>] = []
    @State private var detailSortOrder: [KeyPathComparator<Song>] = []

    @State private var albumFilter: HomeAlbumFilter = .recentlyAdded
    @State private var mostPlayedSongs: [Song] = []
    @State private var topArtists: [HomeTopArtistItem] = []
    @State private var exploreAlbums: [AlbumSummary] = []
    @State private var viewportWidth: CGFloat = 1040

    @State private var selectedAlbum: AlbumSummary?
    @State private var selectedArtist: ArtistSummary?
    @State private var albumSearchText = ""
    @State private var artistSearchText = ""

    @Namespace private var homeAlbumArtworkNamespace
    @Namespace private var homeArtistArtworkNamespace
    @Namespace private var homeArtistAlbumArtworkNamespace

    private let recentSongLimit = 5
    private let recentSongsDetailLimit = 200
    private let mostPlayedLimit = 25
    private let topArtistLimit = 16
    private let exploreAlbumLimit = 16
    private let pageHorizontalPadding: CGFloat = 32

    private var detailTransitionAnimation: Animation {
        reducesMotion ? .easeInOut(duration: 0.16) : .smooth(duration: 0.32)
    }

    private var drillDownAnimation: Animation {
        reducesMotion ? .easeInOut(duration: 0.16) : .spring(duration: 0.32, bounce: 0)
    }

    private var songListDetailTransition: AnyTransition {
        reducesMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity)
    }

    private var isShowingDetail: Bool {
        selectedAlbum != nil || selectedArtist != nil || activeSongListDetail != nil
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var searchTextBinding: Binding<String> {
        Binding(
            get: { searchText },
            set: {
                searchText = $0
                rebuildDisplayedSongs()
            }
        )
    }

    private var sortOrderBinding: Binding<[KeyPathComparator<Song>]> {
        Binding(
            get: { sortOrder },
            set: {
                sortOrder = $0
                rebuildDisplayedSongs()
            }
        )
    }

    private var detailSearchTextBinding: Binding<String> {
        Binding(
            get: { detailSearchText },
            set: {
                detailSearchText = $0
                rebuildDisplayedDetailSongs()
            }
        )
    }

    private var detailSortOrderBinding: Binding<[KeyPathComparator<Song>]> {
        Binding(
            get: { detailSortOrder },
            set: {
                detailSortOrder = $0
                rebuildDisplayedDetailSongs()
            }
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if isSearching {
                    searchResults
                } else {
                    overview
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(isShowingDetail ? 0 : 1)
            .offset(x: activeSongListDetail != nil && !reducesMotion ? -36 : 0)
            .allowsHitTesting(!isShowingDetail)
            .accessibilityHidden(isShowingDetail)
            .zIndex(0)

            if let detail = activeSongListDetail {
                songListDetailView(for: detail)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(songListDetailTransition)
                    .zIndex(1)
            }

            if let selectedArtist, selectedAlbum == nil {
                ArtistDetailView(
                    artist: selectedArtist,
                    searchText: $artistSearchText,
                    artistArtworkTransitionNamespace: homeArtistArtworkNamespace,
                    artistArtworkTransitionID: selectedArtist.id,
                    albumArtworkTransitionNamespace: homeArtistAlbumArtworkNamespace,
                    onBack: {
                        withAnimation(detailTransitionAnimation) {
                            artistSearchText = ""
                            albumSearchText = ""
                            self.selectedArtist = nil
                        }
                    },
                    onAlbumSelect: { album in
                        withAnimation(detailTransitionAnimation) {
                            albumSearchText = ""
                            selectedAlbum = album
                        }
                    }
                )
                .zIndex(2)
            }

            if let selectedAlbum {
                AlbumDetailView(
                    album: selectedAlbum,
                    searchText: $albumSearchText,
                    artworkTransitionNamespace: selectedArtist == nil ? homeAlbumArtworkNamespace : homeArtistAlbumArtworkNamespace,
                    artworkTransitionID: selectedAlbum.id
                ) {
                    withAnimation(detailTransitionAnimation) {
                        albumSearchText = ""
                        self.selectedAlbum = nil
                    }
                }
                .zIndex(3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .transformPreference(LibraryToolbarPreferenceKey.self) { configuration in
            if selectedAlbum == nil && selectedArtist == nil {
                configuration = LibraryToolbarConfiguration(
                    id: activeSongListDetail?.toolbarID ?? "home",
                    searchText: activeSongListDetail != nil ? detailSearchTextBinding : searchTextBinding,
                    searchPrompt: settings.text(.searchSongs),
                    sortOrder: activeSongListDetail != nil ? detailSortOrderBinding : (isSearching ? sortOrderBinding : nil),
                    backTitle: activeSongListDetail != nil ? settings.text(.home) : nil,
                    onBack: activeSongListDetail != nil ? returnHome : nil
                )
            }
        }
        .onAppear(perform: refreshLibraryContent)
        .onChange(of: musicLibrary.songs) { _, _ in refreshLibraryContent() }
        .onChange(of: musicLibrary.playlists) { _, playlists in
            if case .playlist(let id) = activeSongListDetail {
                if playlists.contains(where: { $0.id == id }) {
                    rebuildDisplayedDetailSongs()
                } else {
                    activeSongListDetail = nil
                    detailSearchText = ""
                }
            }
        }
        .onChange(of: musicLibrary.albumSummaries) { _, albums in
            refreshDiscoverySections()
            if let selectedAlbum, !albums.contains(where: { $0.id == selectedAlbum.id }) {
                self.selectedAlbum = nil
                albumSearchText = ""
            }
        }
        .onChange(of: musicLibrary.artistSummaries) { _, artists in
            refreshDiscoverySections()
            if let selectedArtist, !artists.contains(where: { $0.id == selectedArtist.id }) {
                self.selectedArtist = nil
                selectedAlbum = nil
                artistSearchText = ""
                albumSearchText = ""
            }
        }
        .onChange(of: albumFilter) { _, _ in
            refreshExploreAlbums()
        }
        .background {
            HomePlaybackHistoryObserver { songs in
                recentPlaybackSongs = songs
                refreshLibraryContent()
            }
            .frame(width: 0, height: 0)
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
                    suggestedSong: suggestedSong,
                    onShowLyrics: onShowLyrics
                )

                if musicLibrary.songs.isEmpty {
                    EmptyStateView(
                        title: settings.text(.noSongsYet),
                        systemImage: "house.fill",
                        detail: settings.text(.importPrompt),
                        actionTitle: settings.text(.addMusicFolder),
                        action: { MusicFolderImporter.present(for: musicLibrary) }
                    )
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
                        albumArtworkNamespace: homeAlbumArtworkNamespace,
                        activeTransitionAlbumID: selectedArtist == nil ? selectedAlbum?.id : nil,
                        onSelectAlbum: openAlbumDetail,
                        onBrowseAllAlbums: { onNavigate(.albums) }
                    )

                    HomeTopArtistsSection(
                        items: topArtists,
                        contentWidth: contentWidth,
                        sideInset: sideInset,
                        artistArtworkNamespace: homeArtistArtworkNamespace,
                        activeTransitionArtistID: selectedArtist?.id,
                        onSelectArtist: openArtistDetail,
                        onBrowseAllArtists: { onNavigate(.artists) }
                    )

                    HomeQuickPlaylistsSection(
                        mostPlayedSongs: mostPlayedSongs,
                        contentWidth: contentWidth,
                        sideInset: sideInset,
                        onSelectMostPlayed: { openSongListDetail(.mostPlayed) },
                        onSelectPlaylist: { openSongListDetail(.playlist($0.id)) }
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
                        openSongListDetail(.recentSongs)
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
                EmptyStateView(
                    title: settings.text(.noRecentlyPlayed),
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
                    sortOrder: sortOrderBinding
                )
                .frame(height: CGFloat(displayedSongs.count) * 60 + 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func songListDetailView(for detail: SongListDetail) -> some View {
        let playlist: Playlist? = {
            if case .playlist(let id) = detail {
                return musicLibrary.playlists.first { $0.id == id }
            }
            return nil
        }()
        let title: String = {
            switch detail {
            case .recentSongs: return settings.text(.recentlyPlayed)
            case .mostPlayed: return settings.text(.mostPlayed)
            case .playlist: return playlist?.name ?? settings.text(.playlists)
            }
        }()
        let emptySystemImage: String = {
            switch detail {
            case .recentSongs: return "clock"
            case .mostPlayed: return "flame.fill"
            case .playlist: return "music.note.list"
            }
        }()
        let emptyTitle: String = {
            if !detailSearchText.isEmpty { return settings.text(.noMatchingSongs) }
            switch detail {
            case .recentSongs: return settings.text(.noRecentlyPlayed)
            case .mostPlayed: return settings.text(.noSongsYet)
            case .playlist: return settings.text(.emptyPlaylist)
            }
        }()

        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.title2.bold())
                if let description = playlist?.description, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            HStack(spacing: 16) {
                HomeSearchPlaybackControls(songs: displayedDetailSongs)
                Text(settings.songCount(displayedDetailSongs.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if displayedDetailSongs.isEmpty {
                EmptyStateView(
                    title: emptyTitle,
                    systemImage: emptySystemImage,
                    detail: detailSearchText.isEmpty && playlist != nil ? settings.text(.emptyPlaylistHint) : nil
                )
            } else {
                DetailedSongList(
                    songs: displayedDetailSongs,
                    columnPreferenceScope: playlist != nil ? .playlist : .home,
                    bottomContentInset: 112,
                    playlistId: playlist?.id,
                    selectedSongIDs: $detailSelectedSongIDs,
                    sortOrder: detailSortOrderBinding
                )
            }
        }
        .padding(.leading, 28)
        .padding(.top, 28)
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
                EmptyStateView(title: settings.text(.noMatchingSongs), systemImage: "music.note.list")
            } else {
                DetailedSongList(
                    songs: displayedSongs,
                    columnPreferenceScope: .home,
                    bottomContentInset: 112,
                    selectedSongIDs: $selectedSongIDs,
                    sortOrder: sortOrderBinding
                )
            }
        }
        .padding(.leading, 28)
        .padding(.top, 28)
    }

    private func openAlbumDetail(_ album: AlbumSummary) {
        withAnimation(detailTransitionAnimation) {
            albumSearchText = ""
            selectedArtist = nil
            selectedAlbum = album
        }
    }

    private func openArtistDetail(_ artist: ArtistSummary) {
        withAnimation(detailTransitionAnimation) {
            artistSearchText = ""
            albumSearchText = ""
            selectedAlbum = nil
            selectedArtist = artist
        }
    }

    private func refreshLibraryContent() {
        // Combine session history with saved statistics without changing playback counting.
        let songsByID = Dictionary(uniqueKeysWithValues: musicLibrary.songs.map { ($0.id, $0) })
        let recordedSongs = musicLibrary.songs.filter { $0.lastPlayedAt != nil }.sorted {
            ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast)
        }
        var seenSongs = Set<Song.ID>()
        recentSongs = (recentPlaybackSongs + recordedSongs).compactMap { song in
            guard let currentSong = songsByID[song.id], seenSongs.insert(song.id).inserted else { return nil }
            return currentSong
        }
        suggestedSong = recentSongs.first ?? musicLibrary.songs.first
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
        rebuildDisplayedDetailSongs()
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

    private func openSongListDetail(_ detail: SongListDetail) {
        detailSearchText = ""
        detailSortOrder = []
        detailSelectedSongIDs = []
        rebuildDisplayedDetailSongs(for: detail)
        withAnimation(drillDownAnimation) {
            selectedAlbum = nil
            selectedArtist = nil
            activeSongListDetail = detail
        }
    }

    private func rebuildDisplayedDetailSongs(for detailOverride: SongListDetail? = nil) {
        guard let detail = detailOverride ?? activeSongListDetail else {
            displayedDetailSongs = []
            detailSelectedSongIDs = []
            return
        }
        let baseSongs: [Song]
        switch detail {
        case .recentSongs:
            baseSongs = Array(recentSongs.prefix(recentSongsDetailLimit))
        case .mostPlayed:
            baseSongs = mostPlayedSongs
        case .playlist(let id):
            baseSongs = musicLibrary.playlists.first { $0.id == id }?.songs ?? []
        }
        let query = detailSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let songs = baseSongs.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                || $0.artist.localizedCaseInsensitiveContains(query)
                || $0.album.localizedCaseInsensitiveContains(query)
                || $0.displayGenre.localizedCaseInsensitiveContains(query)
        }
        displayedDetailSongs = detailSortOrder.isEmpty ? songs : songs.sorted(using: detailSortOrder)
        detailSelectedSongIDs.formIntersection(Set(displayedDetailSongs.map(\.id)))
    }

    private func returnHome() {
        withAnimation(drillDownAnimation) {
            activeSongListDetail = nil
        }
    }
}

private struct HomePlaybackHistoryObserver: View {
    @EnvironmentObject private var audioPlayer: AudioPlayer
    let onChange: ([Song]) -> Void

    var body: some View {
        Color.clear
            .onAppear(perform: publishHistory)
            .onChange(of: audioPlayer.currentSong?.id) { _, _ in publishHistory() }
            .onChange(of: audioPlayer.history.map(\.id)) { _, _ in publishHistory() }
    }

    private func publishHistory() {
        onChange((audioPlayer.currentSong.map { [$0] } ?? []) + audioPlayer.history)
    }
}

private struct HomeSearchPlaybackControls: View {
    @EnvironmentObject private var audioPlayer: AudioPlayer
    let songs: [Song]

    var body: some View {
        ListPlaybackControls(
            songs: songs,
            playAction: { audioPlayer.play(songs: songs) },
            shuffleAction: { audioPlayer.shuffle(songs: songs) }
        )
    }
}
