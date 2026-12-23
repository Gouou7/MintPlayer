import SwiftUI

struct ArtistsView: View {
    private enum ArtistRoute: Hashable {
        case artist(ArtistSummary)
        case album(AlbumSummary)
    }

    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings
    @State private var searchText = ""
    @State private var path: [ArtistRoute] = []
    @State private var isFolderImporterPresented = false

    private var filteredArtists: [ArtistSummary] {
        guard !searchText.isEmpty else {
            return musicLibrary.artistSummaries
        }

        return musicLibrary.artistSummaries.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            artistGrid
                .navigationDestination(for: ArtistRoute.self) { route in
                    switch route {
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
        .onChange(of: musicLibrary.artistSummaries) { _, artists in
            let validIDs = Set(artists.map(\.id))
            if let firstInvalidIndex = path.firstIndex(where: {
                if case .artist(let artist) = $0 { return !validIDs.contains(artist.id) }
                return false
            }) {
                path.removeSubrange(firstInvalidIndex...)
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
                            NavigationLink(value: ArtistRoute.artist(artist)) {
                                ArtistTile(artist: artist)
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
        .librarySearchable(isEnabled: path.isEmpty, text: $searchText, prompt: settings.text(.searchArtists))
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

    var body: some View {
        VStack(alignment: .center, spacing: 12) {
            ArtworkImage(path: artist.coverPath, cornerRadius: 66, targetSize: CGSize(width: 132, height: 132))
                .frame(width: 132, height: 132)
                .clipShape(Circle())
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
        .navigationTitle(settings.artistName(artist.name))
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
                            ArtistAlbumTile(album: album)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ArtworkImage(path: album.coverPath, cornerRadius: 10, targetSize: CGSize(width: 140, height: 140))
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
