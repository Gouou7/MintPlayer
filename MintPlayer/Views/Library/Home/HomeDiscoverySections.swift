import SwiftUI

enum HomeAlbumFilter: String, CaseIterable, Identifiable {
    case recentlyAdded
    case frequentAlbums

    var id: Self { self }

    var titleKey: L10n.Key {
        switch self {
        case .recentlyAdded: return .recentlyAdded
        case .frequentAlbums: return .frequentAlbums
        }
    }
}

struct HomeTopArtistItem: Identifiable, Hashable {
    let artist: ArtistSummary
    let playCount: Int

    var id: String { artist.id }
}

struct HomeExploreAlbumsSection: View {
    @EnvironmentObject private var audioPlayer: AudioPlayer
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    @Binding var filter: HomeAlbumFilter
    let albums: [AlbumSummary]
    let totalAlbumCount: Int
    let contentWidth: CGFloat
    let sideInset: CGFloat
    let albumArtworkNamespace: Namespace.ID
    var activeTransitionAlbumID: AlbumSummary.ID? = nil
    let onSelectAlbum: (AlbumSummary) -> Void
    let onBrowseAllAlbums: () -> Void

    var body: some View {
        if !albums.isEmpty {
            VStack(alignment: .center, spacing: 10) {
                HStack(alignment: .center, spacing: 14) {
                    Text(settings.text(.exploreAlbums))
                        .font(.title2.bold())

                    filterSwitcher

                    Spacer(minLength: 8)

                    Button(action: onBrowseAllAlbums) {
                        HStack(spacing: 4) {
                            Text(settings.allAlbumsCount(totalAlbumCount))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
                .frame(width: contentWidth)

                HomeHorizontalShelf(sideInset: sideInset, spacing: 18) {
                    ForEach(albums) { album in
                        HomeAlbumCard(
                            album: album,
                            albumArtworkNamespace: albumArtworkNamespace,
                            enablesArtworkTransition: activeTransitionAlbumID != album.id,
                            onSelect: { onSelectAlbum(album) },
                            onPlay: {
                                let songs = musicLibrary.songs(forAlbum: album)
                                audioPlayer.play(songs: songs)
                            },
                            onShuffle: {
                                let songs = musicLibrary.songs(forAlbum: album)
                                audioPlayer.shuffle(songs: songs)
                            }
                        )
                        .frame(width: 164)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var filterSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(HomeAlbumFilter.allCases) { option in
                let isSelected = filter == option
                Button {
                    withAnimation(reducesMotion ? nil : .snappy(duration: 0.2)) {
                        filter = option
                    }
                } label: {
                    Text(settings.text(option.titleKey))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background {
                            if isSelected {
                                Capsule().fill(Color.primary.opacity(0.12))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.05), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

struct HomeTopArtistsSection: View {
    @EnvironmentObject private var settings: SettingsManager

    let items: [HomeTopArtistItem]
    let contentWidth: CGFloat
    let sideInset: CGFloat
    let artistArtworkNamespace: Namespace.ID
    var activeTransitionArtistID: ArtistSummary.ID? = nil
    let onSelectArtist: (ArtistSummary) -> Void
    let onBrowseAllArtists: () -> Void

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .center, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(settings.text(.topArtists))
                        .font(.title2.bold())
                    Spacer(minLength: 8)
                    Button(action: onBrowseAllArtists) {
                        HStack(spacing: 4) {
                            Text(settings.text(.allArtists))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
                .frame(width: contentWidth)

                HomeHorizontalShelf(sideInset: sideInset, spacing: 18) {
                    ForEach(items) { item in
                        Button {
                            onSelectArtist(item.artist)
                        } label: {
                            VStack(spacing: 10) {
                                ArtworkImage(
                                    path: item.artist.coverPath,
                                    cornerRadius: 52,
                                    targetSize: CGSize(width: 104, height: 104)
                                )
                                .frame(width: 104, height: 104)
                                .clipShape(Circle())
                                .homeMatchedGeometryIfEnabled(
                                    activeTransitionArtistID != item.artist.id,
                                    id: item.artist.id,
                                    in: artistArtworkNamespace
                                )
                                .shadow(color: .black.opacity(0.20), radius: 10, x: 0, y: 6)
                                .accessibilityHidden(true)

                                VStack(spacing: 2) {
                                    Text(settings.artistName(item.artist.name))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Text(artistMetric(for: item))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 118)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(MintContentButtonStyle(cornerRadius: 14, hoverOutset: 6))
                        .accessibilityLabel("\(settings.artistName(item.artist.name)), \(artistMetric(for: item))")
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func artistMetric(for item: HomeTopArtistItem) -> String {
        if item.playCount > 0 {
            return settings.playCountShort(item.playCount)
        }
        return settings.songCount(item.artist.songCount)
    }
}

struct HomeQuickPlaylistsSection: View {
    @EnvironmentObject private var audioPlayer: AudioPlayer
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager

    let mostPlayedSongs: [Song]
    let contentWidth: CGFloat
    let sideInset: CGFloat
    let onSelectMostPlayed: () -> Void
    let onSelectPlaylist: (Playlist) -> Void

    var body: some View {
        if !mostPlayedSongs.isEmpty || !musicLibrary.playlists.isEmpty {
            VStack(alignment: .center, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(settings.text(.quickPlaylists))
                        .font(.title2.bold())
                    Spacer(minLength: 8)
                    if !musicLibrary.playlists.isEmpty {
                        Text(settings.playlistCount(musicLibrary.playlists.count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: contentWidth)

                HomeHorizontalShelf(sideInset: sideInset, spacing: 14) {
                    if !mostPlayedSongs.isEmpty {
                        quickTile(
                            title: settings.text(.mostPlayed),
                            subtitle: settings.text(.topTracksCount, mostPlayedSongs.count),
                            systemImage: "flame.fill"
                        ) {
                            onSelectMostPlayed()
                        }
                        .contextMenu {
                            Button {
                                audioPlayer.play(songs: mostPlayedSongs)
                            } label: {
                                Label(settings.text(.play), systemImage: "play.fill")
                            }
                            Button {
                                audioPlayer.shuffle(songs: mostPlayedSongs)
                            } label: {
                                Label(settings.text(.shuffle), systemImage: "shuffle")
                            }
                        }
                    }

                    ForEach(musicLibrary.playlists) { playlist in
                        quickTile(
                            title: playlist.name,
                            subtitle: settings.songCount(playlist.songs.count),
                            systemImage: "music.note.list"
                        ) {
                            onSelectPlaylist(playlist)
                        }
                        .contextMenu {
                            Button {
                                audioPlayer.play(songs: playlist.songs)
                            } label: {
                                Label(settings.text(.play), systemImage: "play.fill")
                            }
                            .disabled(playlist.songs.isEmpty)
                            Button {
                                audioPlayer.shuffle(songs: playlist.songs)
                            } label: {
                                Label(settings.text(.shuffle), systemImage: "shuffle")
                            }
                            .disabled(playlist.songs.isEmpty)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func quickTile(
        title: String,
        subtitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(width: 236, height: 62, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .buttonStyle(MintContentButtonStyle(cornerRadius: 14, hoverOutset: 0))
        .accessibilityLabel("\(title), \(subtitle)")
    }
}

private struct HomeHorizontalShelf<Content: View>: View {
    private struct ScrollEdgeState: Equatable {
        var currentOffset: CGFloat = 0
        var maxOffset: CGFloat = 0
        var visibleWidth: CGFloat = 0

        var canScrollLeading: Bool { currentOffset > 4 }
        var canScrollTrailing: Bool { currentOffset < maxOffset - 4 }
    }

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var scrollPosition = ScrollPosition(edge: .leading)
    @State private var scrollEdge = ScrollEdgeState()
    @State private var isHovered = false

    let sideInset: CGFloat
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    content()
                }
                .scrollTargetLayout()
            }
            .scrollPosition($scrollPosition)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, sideInset, for: .scrollContent)
            .contentMargins(.vertical, 8, for: .scrollContent)
            .onScrollGeometryChange(for: ScrollEdgeState.self) { geometry in
                let leadingInset = geometry.contentInsets.leading
                let trailingInset = geometry.contentInsets.trailing
                let currentOffset = max(0, geometry.contentOffset.x + leadingInset)
                let totalWidth = geometry.contentSize.width + leadingInset + trailingInset
                let maxOffset = max(0, totalWidth - geometry.containerSize.width)
                return ScrollEdgeState(
                    currentOffset: currentOffset,
                    maxOffset: maxOffset,
                    visibleWidth: geometry.containerSize.width
                )
            } action: { _, newValue in
                scrollEdge = newValue
            }

            if isHovered && scrollEdge.canScrollLeading {
                HStack {
                    shelfScrollButton(systemImage: "chevron.left") {
                        scrollBy(-1)
                    }
                    .padding(.leading, 10)
                    Spacer()
                }
                .transition(.opacity)
            }

            if isHovered && scrollEdge.canScrollTrailing {
                HStack {
                    Spacer()
                    shelfScrollButton(systemImage: "chevron.right") {
                        scrollBy(1)
                    }
                    .padding(.trailing, 10)
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .onHover { hovering in
            withAnimation(reducesMotion ? nil : .easeInOut(duration: 0.16)) {
                isHovered = hovering
            }
        }
    }

    private func scrollBy(_ direction: CGFloat) {
        let step = max(scrollEdge.visibleWidth * 0.72, 240)
        let target = min(max(scrollEdge.currentOffset + direction * step, 0), scrollEdge.maxOffset)
        withAnimation(reducesMotion ? nil : .smooth(duration: 0.32)) {
            scrollPosition.scrollTo(x: target)
        }
    }

    private func shelfScrollButton(systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 28, height: 52)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.24), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(MintPlainIconButtonStyle(shape: AnyShape(Capsule()), hoverSize: CGSize(width: 28, height: 52)))
    }
}

private struct HomeAlbumCard: View {
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isHovered = false

    let album: AlbumSummary
    let albumArtworkNamespace: Namespace.ID
    let enablesArtworkTransition: Bool
    let onSelect: () -> Void
    let onPlay: () -> Void
    let onShuffle: () -> Void

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                Button(action: onSelect) {
                    ArtworkImage(
                        path: album.coverPath,
                        cornerRadius: 12,
                        targetSize: CGSize(width: 164, height: 164)
                    )
                    .homeMatchedGeometryIfEnabled(
                        enablesArtworkTransition,
                        id: album.id,
                        in: albumArtworkNamespace
                    )
                    .frame(width: 164, height: 164)
                    .shadow(color: .black.opacity(0.20), radius: 12, x: 0, y: 6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(settings.albumName(album.title)), \(subtitle)")

                if isHovered {
                    Button(action: onPlay) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .shadow(color: .black.opacity(0.24), radius: 8, x: 0, y: 4)
                    .padding(10)
                    .accessibilityLabel("\(settings.text(.play)) \(settings.albumName(album.title))")
                    .transition(reducesMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
                }
            }

            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.albumName(album.title))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(6)
        .background {
            if isHovered {
                cardShape.fill(MintTheme.hoverFill)
            }
        }
        .overlay {
            if isHovered {
                cardShape
                    .stroke(MintTheme.contentHoverStroke, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .padding(-6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onHover { hovering in
            withAnimation(reducesMotion ? nil : .easeInOut(duration: 0.16)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button(action: onPlay) {
                Label(settings.text(.play), systemImage: "play.fill")
            }
            Button(action: onShuffle) {
                Label(settings.text(.shuffle), systemImage: "shuffle")
            }
        }
    }

    private var subtitle: String {
        let artist = settings.artistName(album.artist)
        return album.year > 0 ? "\(artist) · \(album.year)" : artist
    }
}

private extension View {
    @ViewBuilder
    func homeMatchedGeometryIfEnabled(
        _ isEnabled: Bool,
        id: String,
        in namespace: Namespace.ID
    ) -> some View {
        if isEnabled {
            matchedGeometryEffect(id: id, in: namespace, properties: .frame)
        } else {
            self
        }
    }
}
