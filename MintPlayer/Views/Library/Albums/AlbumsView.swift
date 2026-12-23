import SwiftUI

struct AlbumsView: View {
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.isPlayerOverlayPresented) private var isPlayerOverlayPresented

    @State private var searchText = ""
    @State private var selectedAlbum: AlbumSummary?
    @State private var isFolderImporterPresented = false
    @Namespace private var albumArtworkTransitionNamespace

    private var transitionAnimation: Animation {
        reducesMotion ? .easeInOut(duration: 0.16) : .smooth(duration: 0.32)
    }

    private var filteredAlbums: [AlbumSummary] {
        guard !searchText.isEmpty else {
            return musicLibrary.albumSummaries
        }

        return musicLibrary.albumSummaries
            .filter { album in
                album.title.localizedCaseInsensitiveContains(searchText) ||
                    album.artist.localizedCaseInsensitiveContains(searchText)
            }
    }

    var body: some View {
        ZStack(alignment: .top) {
            albumGrid
                .opacity(selectedAlbum == nil ? 1 : 0)
                .allowsHitTesting(selectedAlbum == nil)
                .accessibilityHidden(selectedAlbum != nil)
                .zIndex(0)

            if let selectedAlbum {
                AlbumDetailView(
                    album: selectedAlbum,
                    artworkTransitionNamespace: albumArtworkTransitionNamespace,
                    artworkTransitionID: selectedAlbum.id
                )
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .librarySearchable(isEnabled: selectedAlbum == nil, text: $searchText, prompt: settings.text(.searchAlbums))
        .navigationTitle(selectedAlbum.map { settings.albumName($0.title) } ?? settings.text(.albums))
        .toolbar {
            if selectedAlbum != nil && !isPlayerOverlayPresented {
                ToolbarItem(placement: .navigation) {
                    Button {
                        withAnimation(transitionAnimation) {
                            selectedAlbum = nil
                        }
                    } label: {
                        Label(settings.text(.back), systemImage: "chevron.left")
                    }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut("[", modifiers: .command)
                    .help(settings.text(.back))
                }
            }
        }
        .onChange(of: musicLibrary.albumSummaries) { _, albums in
            guard let selectedAlbum else { return }
            if !albums.contains(where: { $0.id == selectedAlbum.id }) {
                self.selectedAlbum = nil
            }
        }
    }

    private var albumGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if filteredAlbums.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity, minHeight: 420)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 22)], spacing: 28) {
                        ForEach(filteredAlbums, id: \.id) { album in
                            Button {
                                withAnimation(transitionAnimation) {
                                    selectedAlbum = album
                                }
                            } label: {
                                AlbumTile(
                                    album: album,
                                    artworkTransitionNamespace: albumArtworkTransitionNamespace,
                                    enablesArtworkTransition: selectedAlbum?.id != album.id
                                )
                            }
                            .buttonStyle(MintContentButtonStyle())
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
                Label(settings.text(.noAlbumsYet), systemImage: "square.stack")
            } description: {
                Text(settings.text(.importPrompt))
            } actions: {
                Button(settings.text(.addMusicFolder)) {
                    isFolderImporterPresented = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView(settings.text(.noMatchingAlbums), systemImage: "magnifyingglass")
        }
    }
}

private struct AlbumTile: View {
    @Environment(SettingsManager.self) private var settings
    let album: AlbumSummary
    let artworkTransitionNamespace: Namespace.ID
    let enablesArtworkTransition: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ArtworkImage(path: album.coverPath, cornerRadius: 10, targetSize: CGSize(width: 150, height: 150))
                .matchedGeometryEffectIfPresent(
                    id: enablesArtworkTransition ? album.id : nil,
                    in: artworkTransitionNamespace,
                    properties: .frame
                )
                .frame(width: 150, height: 150)
                .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 8)

            VStack(alignment: .leading, spacing: 4) {
                Text(settings.albumName(album.title))
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(settings.artistName(album.artist))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(album.year > 0 ? "\(album.year) · \(settings.songCount(album.songCount))" : settings.songCount(album.songCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 150, alignment: .leading)
        }
    }
}

struct AlbumDetailView: View {
    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings

    let album: AlbumSummary
    var artworkTransitionNamespace: Namespace.ID?
    var artworkTransitionID: String?

    @State private var albumSongs: [Song] = []
    @State private var visibleSongs: [Song] = []
    @State private var selectedSongIDs = Set<Song.ID>()
    @State private var songSortOrder: [KeyPathComparator<Song>] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                albumHeader

                DetailedSongList(
                    songs: visibleSongs,
                    columnPreferenceScope: .albumDetail,
                    selectedSongIDs: $selectedSongIDs,
                    sortOrder: $songSortOrder
                )
                .frame(height: songTableHeight(for: visibleSongs.count))
                .frame(maxWidth: .infinity)

                Text(footerText)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 42)
            .padding(.top, 32)
            .padding(.bottom, 150)
        }
        .task(id: album.id) {
            refreshSongs()
        }
        .onChange(of: songSortOrder) {
            refreshVisibleSongs()
        }
        .onChange(of: musicLibrary.songs) {
            albumSongs = musicLibrary.songs(forAlbum: album)
            refreshVisibleSongs()
        }
    }

    private var albumHeader: some View {
        ArtworkHeaderLayout(spacing: 29, minimumHorizontalInfoWidth: 320) {
            albumArtwork
            albumHeaderInfo
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    private var albumArtwork: some View {
        ArtworkImage(
            path: musicLibrary.albumSummaries.first { $0.id == album.id }?.coverPath,
            cornerRadius: 16,
            targetSize: CGSize(width: 238, height: 238)
        )
        .matchedGeometryEffectIfPresent(
            id: artworkTransitionID,
            in: artworkTransitionNamespace,
            properties: .frame
        )
        .frame(width: 238, height: 238)
        .shadow(color: .black.opacity(0.28), radius: 17, x: 0, y: 11)
    }

    private var albumHeaderInfo: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(settings.albumName(album.title))
                .font(.system(size: 28, weight: .bold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(settings.artistName(album.artist))
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.72))
                .lineLimit(1)
                .truncationMode(.tail)

            Text(albumDetailText)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ListPlaybackControls(
                songs: albumSongs,
                playAction: playAlbum,
                shuffleAction: shuffleAlbum
            )
            .padding(.top, 44)
        }
    }

    private var albumDetailText: String {
        var values: [String] = []
        if let genre = albumSongs.first?.genre, !genre.isEmpty {
            values.append(genre)
        }
        if album.year > 0 {
            values.append("\(album.year)")
        }
        values.append(settings.songCount(album.songCount))
        return values.joined(separator: " · ")
    }

    private var footerText: String {
        "\(settings.songCount(albumSongs.count)) · \(formatDuration(albumSongs.reduce(0) { $0 + $1.duration }))"
    }

    private func playAlbum() {
        audioPlayer.play(songs: albumSongs)
    }

    private func shuffleAlbum() {
        audioPlayer.shuffle(songs: albumSongs)
    }

    private func refreshSongs() {
        albumSongs = musicLibrary.songs(forAlbum: album)
        selectedSongIDs = []
        refreshVisibleSongs()
    }

    private func refreshVisibleSongs() {
        visibleSongs = songSortOrder.isEmpty ? albumSongs : albumSongs.sorted(using: songSortOrder)
        selectedSongIDs = selectedSongIDs.filter { id in
            visibleSongs.contains { $0.id == id }
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        return "\(minutes) \(settings.text(.minutesShort))"
    }

    private func songTableHeight(for count: Int) -> CGFloat {
        min(max(CGFloat(max(count, 1)) * 58 + 36, 180), 620)
    }
}

extension View {
    @ViewBuilder
    func matchedGeometryEffectIfPresent(
        id: String?,
        in namespace: Namespace.ID?,
        properties: MatchedGeometryProperties = .frame
    ) -> some View {
        if let id, let namespace {
            matchedGeometryEffect(id: id, in: namespace, properties: properties)
        } else {
            self
        }
    }
}

struct ArtworkHeaderLayout: Layout {
    let spacing: CGFloat
    let minimumHorizontalInfoWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }

        let artworkSize = subviews[0].sizeThatFits(.unspecified)
        let proposalWidth = proposal.width

        if usesHorizontalLayout(width: proposalWidth, artworkWidth: artworkSize.width) {
            let availableInfoWidth = max((proposalWidth ?? 0) - artworkSize.width - spacing, 0)
            let infoSize = subviews[1].sizeThatFits(ProposedViewSize(width: availableInfoWidth, height: nil))
            return CGSize(
                width: proposalWidth ?? artworkSize.width + spacing + infoSize.width,
                height: max(artworkSize.height, infoSize.height)
            )
        }

        let infoSize = subviews[1].sizeThatFits(ProposedViewSize(width: proposalWidth, height: nil))
        return CGSize(
            width: proposalWidth ?? max(artworkSize.width, infoSize.width),
            height: artworkSize.height + spacing + infoSize.height
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }

        let artworkSize = subviews[0].sizeThatFits(.unspecified)

        if usesHorizontalLayout(width: bounds.width, artworkWidth: artworkSize.width) {
            let infoWidth = max(bounds.width - artworkSize.width - spacing, 0)
            let infoSize = subviews[1].sizeThatFits(ProposedViewSize(width: infoWidth, height: nil))
            let artworkY = bounds.minY + (bounds.height - artworkSize.height) / 2
            let infoY = bounds.minY + (bounds.height - infoSize.height) / 2

            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: artworkY),
                proposal: ProposedViewSize(artworkSize)
            )
            subviews[1].place(
                at: CGPoint(x: bounds.minX + artworkSize.width + spacing, y: infoY),
                proposal: ProposedViewSize(width: infoWidth, height: infoSize.height)
            )
        } else {
            let infoSize = subviews[1].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY),
                proposal: ProposedViewSize(artworkSize)
            )
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + artworkSize.height + spacing),
                proposal: ProposedViewSize(width: bounds.width, height: infoSize.height)
            )
        }
    }

    private func usesHorizontalLayout(width: CGFloat?, artworkWidth: CGFloat) -> Bool {
        guard let width else { return true }
        return width >= artworkWidth + spacing + minimumHorizontalInfoWidth
    }
}
