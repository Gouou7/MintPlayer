import SwiftUI

struct ArtistsView: View {
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.isPlayerOverlayPresented) private var isPlayerOverlayPresented

    @State private var searchText = ""
    @State private var selectedArtist: ArtistSummary?
    @State private var selectedAlbum: AlbumSummary?
    @State private var isFolderImporterPresented = false
    @Namespace private var artistArtworkTransitionNamespace
    @Namespace private var artistAlbumArtworkTransitionNamespace

    private var detailTransitionAnimation: Animation {
        reducesMotion ? .easeInOut(duration: 0.16) : .smooth(duration: 0.32)
    }

    private var isShowingDetail: Bool {
        selectedArtist != nil || selectedAlbum != nil
    }

    private var filteredArtists: [ArtistSummary] {
        guard !searchText.isEmpty else {
            return musicLibrary.artistSummaries
        }

        return musicLibrary.artistSummaries.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            artistGrid
                .opacity(isShowingDetail ? 0 : 1)
                .allowsHitTesting(!isShowingDetail)
                .accessibilityHidden(isShowingDetail)
                .zIndex(0)

            if let selectedArtist {
                ArtistDetailView(
                    artist: selectedArtist,
                    artistArtworkTransitionNamespace: artistArtworkTransitionNamespace,
                    artistArtworkTransitionID: selectedArtist.id,
                    albumArtworkTransitionNamespace: artistAlbumArtworkTransitionNamespace,
                    activeTransitionAlbumID: selectedAlbum?.id
                ) { album in
                    withAnimation(detailTransitionAnimation) {
                        selectedAlbum = album
                    }
                }
                .opacity(selectedAlbum == nil ? 1 : 0)
                .allowsHitTesting(selectedAlbum == nil)
                .accessibilityHidden(selectedAlbum != nil)
                .transition(.opacity)
                .zIndex(1)
            }

            if let selectedAlbum {
                AlbumDetailView(
                    album: selectedAlbum,
                    artworkTransitionNamespace: artistAlbumArtworkTransitionNamespace,
                    artworkTransitionID: selectedAlbum.id
                )
                .transition(.opacity)
                .zIndex(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .librarySearchable(isEnabled: !isShowingDetail, text: $searchText, prompt: settings.text(.searchArtists))
        .navigationTitle(currentNavigationTitle)
        .toolbar {
            if isShowingDetail && !isPlayerOverlayPresented {
                ToolbarItem(placement: .navigation) {
                    Button(action: navigateBack) {
                        Label(settings.text(.back), systemImage: "chevron.left")
                    }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut("[", modifiers: .command)
                    .help(settings.text(.back))
                }
            }
        }
        .onChange(of: musicLibrary.artistSummaries) { _, artists in
            guard let selectedArtist else { return }
            if !artists.contains(where: { $0.id == selectedArtist.id }) {
                self.selectedArtist = nil
                selectedAlbum = nil
            }
        }
        .onChange(of: musicLibrary.albumSummaries) { _, albums in
            guard let selectedAlbum else { return }
            if !albums.contains(where: { $0.id == selectedAlbum.id }) {
                self.selectedAlbum = nil
            }
        }
    }

    private var currentNavigationTitle: String {
        if let selectedAlbum {
            return settings.albumName(selectedAlbum.title)
        }
        if let selectedArtist {
            return settings.artistName(selectedArtist.name)
        }
        return settings.text(.artists)
    }

    private func navigateBack() {
        withAnimation(detailTransitionAnimation) {
            if selectedAlbum != nil {
                selectedAlbum = nil
            } else if selectedArtist != nil {
                selectedArtist = nil
            }
        }
    }

    private var artistGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if filteredArtists.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity, minHeight: 420)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 22)], spacing: 28) {
                        ForEach(filteredArtists, id: \.id) { artist in
                            Button {
                                withAnimation(detailTransitionAnimation) {
                                    selectedArtist = artist
                                    selectedAlbum = nil
                                }
                            } label: {
                                ArtistTile(
                                    artist: artist,
                                    artworkTransitionNamespace: artistArtworkTransitionNamespace,
                                    enablesArtworkTransition: selectedArtist?.id != artist.id
                                )
                            }
                            .buttonStyle(MintContentButtonStyle(cornerRadius: 14))
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 32)
            .padding(.bottom, 132)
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
    }

    @ViewBuilder
    private var emptyState: some View {
        if searchText.isEmpty {
            ContentUnavailableView {
                Label(settings.text(.noArtistsYet), systemImage: "music.mic")
            } description: {
                Text(settings.text(.importPrompt))
            } actions: {
                Button(settings.text(.addMusicFolder)) {
                    isFolderImporterPresented = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView(settings.text(.noMatchingArtists), systemImage: "magnifyingglass")
        }
    }
}

private struct ArtistTile: View {
    @Environment(SettingsManager.self) private var settings
    let artist: ArtistSummary
    let artworkTransitionNamespace: Namespace.ID
    let enablesArtworkTransition: Bool

    var body: some View {
        VStack(alignment: .center, spacing: 12) {
            ArtworkImage(path: artist.coverPath, cornerRadius: 66, targetSize: CGSize(width: 132, height: 132))
                .frame(width: 132, height: 132)
                .clipShape(Circle())
                .matchedGeometryEffectIfPresent(
                    id: enablesArtworkTransition ? artist.id : nil,
                    in: artworkTransitionNamespace,
                    properties: .frame
                )
                .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 7)

            VStack(alignment: .center, spacing: 4) {
                Text(settings.artistName(artist.name))
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(countSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 140)
        }
    }

    private var countSummary: String {
        "\(settings.albumCount(artist.albumCount)) · \(settings.songCount(artist.songCount))"
    }
}

struct ArtistDetailView: View {
    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings

    let artist: ArtistSummary
    var artistArtworkTransitionNamespace: Namespace.ID?
    var artistArtworkTransitionID: String?
    var albumArtworkTransitionNamespace: Namespace.ID?
    var activeTransitionAlbumID: AlbumSummary.ID?
    let onAlbumSelect: (AlbumSummary) -> Void

    @State private var selectedSongIDs = Set<Song.ID>()
    @State private var songSortOrder = [KeyPathComparator(\Song.album), KeyPathComparator(\Song.title)]

    private var artistAlbums: [AlbumSummary] {
        musicLibrary.albums(forArtist: artist)
    }

    private var artistSongs: [Song] {
        musicLibrary.songsForArtistPlayback(artist)
    }

    private var visibleArtistSongs: [Song] {
        artistSongs.sorted(using: songSortOrder)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                artistHeader

                if artistAlbums.isEmpty && visibleArtistSongs.isEmpty {
                    ContentUnavailableView(
                        settings.text(.noMatchingArtistMusic),
                        systemImage: "music.mic"
                    )
                    .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    artistAlbumsSection
                    artistSongsSection
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 42)
            .padding(.top, 32)
            .padding(.bottom, 150)
        }
        .onChange(of: visibleArtistSongs) {
            pruneSongSelection()
        }
    }

    @ViewBuilder
    private var artistAlbumsSection: some View {
        if !artistAlbums.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text(settings.text(.albums))
                    .font(.title.bold())

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 20)], spacing: 24) {
                    ForEach(artistAlbums, id: \.id) { album in
                        Button {
                            onAlbumSelect(album)
                        } label: {
                            ArtistAlbumTile(
                                album: album,
                                artworkTransitionNamespace: albumArtworkTransitionNamespace,
                                artworkTransitionID: activeTransitionAlbumID != album.id ? album.id : nil
                            )
                        }
                        .buttonStyle(MintContentButtonStyle())
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var artistSongsSection: some View {
        if !visibleArtistSongs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(settings.text(.songs))
                    .font(.title.bold())
                    .padding(.bottom, 4)

                DetailedSongList(
                    songs: visibleArtistSongs,
                    columnPreferenceScope: .artistDetail,
                    selectedSongIDs: $selectedSongIDs,
                    sortOrder: $songSortOrder
                )
                .frame(height: songTableHeight(for: visibleArtistSongs.count))
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var artistHeader: some View {
        ArtworkHeaderLayout(spacing: 28, minimumHorizontalInfoWidth: 300) {
            artistArtwork
            artistHeaderInfo
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    private var artistArtwork: some View {
        ArtworkImage(
            path: musicLibrary.artistSummaries.first { $0.id == artist.id }?.coverPath,
            cornerRadius: 82,
            targetSize: CGSize(width: 164, height: 164)
        )
        .frame(width: 164, height: 164)
        .clipShape(Circle())
        .matchedGeometryEffectIfPresent(
            id: artistArtworkTransitionID,
            in: artistArtworkTransitionNamespace,
            properties: .frame
        )
        .shadow(color: .black.opacity(0.22), radius: 13, x: 0, y: 7)
    }

    private var artistHeaderInfo: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(settings.artistName(artist.name))
                .font(.system(size: 31, weight: .bold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(settings.albumCount(artist.albumCount)) · \(settings.songCount(artist.songCount))")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ListPlaybackControls(
                songs: artistSongs,
                playAction: playArtist,
                shuffleAction: shuffleArtist
            )
            .padding(.top, 14)
        }
    }

    private func playArtist() {
        audioPlayer.play(songs: artistSongs)
    }

    private func shuffleArtist() {
        audioPlayer.shuffle(songs: artistSongs)
    }

    private func pruneSongSelection() {
        let visibleIDs = Set(visibleArtistSongs.map(\.id))
        selectedSongIDs = selectedSongIDs.filter { visibleIDs.contains($0) }
    }

    private func songTableHeight(for count: Int) -> CGFloat {
        min(max(CGFloat(max(count, 1)) * 58 + 36, 180), 620)
    }
}

private struct ArtistAlbumTile: View {
    @Environment(SettingsManager.self) private var settings
    let album: AlbumSummary
    let artworkTransitionNamespace: Namespace.ID?
    let artworkTransitionID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ArtworkImage(path: album.coverPath, cornerRadius: 10, targetSize: CGSize(width: 140, height: 140))
                .matchedGeometryEffectIfPresent(
                    id: artworkTransitionID,
                    in: artworkTransitionNamespace,
                    properties: .frame
                )
                .frame(width: 140, height: 140)
                .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 6)
            Text(settings.albumName(album.title))
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(album.year > 0 ? "\(album.year)" : settings.songCount(album.songCount))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 140, alignment: .leading)
        .contentShape(Rectangle())
    }
}
