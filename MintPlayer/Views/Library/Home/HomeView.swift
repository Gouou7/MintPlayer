import SwiftUI

struct HomeView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager

    let onNavigate: (LibrarySelection) -> Void
    let onShowLyrics: () -> Void

    @State private var searchText = ""
    @State private var showsRecentSongs = false
    @State private var recentSearchText = ""
    @State private var recentSongs: [Song] = []
    @State private var recentPlaybackSongs: [Song] = []
    @State private var suggestedSong: Song?
    @State private var displayedSongs: [Song] = []
    @State private var displayedRecentSongs: [Song] = []
    @State private var selectedSongIDs = Set<Song.ID>()
    @State private var recentSelectedSongIDs = Set<Song.ID>()
    @State private var sortOrder: [KeyPathComparator<Song>] = []
    @State private var recentSortOrder: [KeyPathComparator<Song>] = []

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

    private var overviewTransition: AnyTransition {
        reducesMotion ? .opacity : .move(edge: .leading).combined(with: .opacity)
    }

    private var recentDetailTransition: AnyTransition {
        reducesMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity)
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

    private var recentSearchTextBinding: Binding<String> {
        Binding(
            get: { recentSearchText },
            set: {
                recentSearchText = $0
                rebuildDisplayedRecentSongs()
            }
        )
    }

    private var recentSortOrderBinding: Binding<[KeyPathComparator<Song>]> {
        Binding(
            get: { recentSortOrder },
            set: {
                recentSortOrder = $0
                rebuildDisplayedRecentSongs()
            }
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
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
            } else if let selectedArtist {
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
            } else if showsRecentSongs {
                recentSongsDetail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(recentDetailTransition)
                    .zIndex(1)
            } else {
                Group {
                    if isSearching {
                        searchResults
                    } else {
                        overview
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(overviewTransition)
                .zIndex(0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .transformPreference(LibraryToolbarPreferenceKey.self) { configuration in
            if selectedAlbum == nil && selectedArtist == nil {
                configuration = LibraryToolbarConfiguration(
                    id: showsRecentSongs ? "home.recentSongs" : "home",
                    searchText: showsRecentSongs ? recentSearchTextBinding : searchTextBinding,
                    searchPrompt: settings.text(.searchSongs),
                    sortOrder: showsRecentSongs ? recentSortOrderBinding : (isSearching ? sortOrderBinding : nil),
                    backTitle: showsRecentSongs ? settings.text(.home) : nil,
                    onBack: showsRecentSongs ? returnHome : nil
                )
            }
        }
        .onAppear(perform: refreshLibraryContent)
        .onChange(of: musicLibrary.songs) { _, _ in refreshLibraryContent() }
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
                        onSelectAlbum: openAlbumDetail,
                        onBrowseAllAlbums: { onNavigate(.albums) }
                    )

                    HomeTopArtistsSection(
                        items: topArtists,
                        contentWidth: contentWidth,
                        sideInset: sideInset,
                        artistArtworkNamespace: homeArtistArtworkNamespace,
                        onSelectArtist: openArtistDetail,
                        onBrowseAllArtists: { onNavigate(.artists) }
                    )

                    HomeQuickPlaylistsSection(
                        mostPlayedSongs: mostPlayedSongs,
                        contentWidth: contentWidth,
                        sideInset: sideInset,
                        onNavigate: onNavigate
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
                        recentSearchText = ""
                        rebuildDisplayedRecentSongs()
                        withAnimation(drillDownAnimation) {
                            showsRecentSongs = true
                        }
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

    private var recentSongsDetail: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(settings.text(.recentlyPlayed))
                .font(.title2.bold())
            HStack(spacing: 16) {
                HomeSearchPlaybackControls(songs: displayedRecentSongs)
                Text(settings.songCount(displayedRecentSongs.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if displayedRecentSongs.isEmpty {
                EmptyStateView(
                    title: settings.text(recentSearchText.isEmpty ? .noRecentlyPlayed : .noMatchingSongs),
                    systemImage: "clock"
                )
            } else {
                DetailedSongList(
                    songs: displayedRecentSongs,
                    columnPreferenceScope: .home,
                    bottomContentInset: 112,
                    selectedSongIDs: $recentSelectedSongIDs,
                    sortOrder: recentSortOrderBinding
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
        rebuildDisplayedRecentSongs()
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

    private func rebuildDisplayedRecentSongs() {
        let query = recentSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let songs = recentSongs.prefix(recentSongsDetailLimit).filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
                || $0.artist.localizedCaseInsensitiveContains(query)
                || $0.album.localizedCaseInsensitiveContains(query)
                || $0.displayGenre.localizedCaseInsensitiveContains(query)
        }
        displayedRecentSongs = recentSortOrder.isEmpty ? songs : songs.sorted(using: recentSortOrder)
        recentSelectedSongIDs.formIntersection(Set(displayedRecentSongs.map(\.id)))
    }

    private func returnHome() {
        withAnimation(drillDownAnimation) {
            showsRecentSongs = false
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
