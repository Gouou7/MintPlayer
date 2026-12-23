import SwiftUI
import AppKit

struct PlayerBarView: View {
    @EnvironmentObject private var audioPlayer: AudioPlayer
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager
    @State private var isQueuePresented = false
    @State private var isVolumePresented = false
    @State private var previousButtonWiggleID = 0
    @State private var nextButtonWiggleID = 0

    var onArtworkClick: () -> Void = {}

    private let artworkSize: CGFloat = 38
    private let barHeight: CGFloat = 50
    private let infoMinWidth: CGFloat = 190
    private let infoIdealWidth: CGFloat = 360
    private let infoMaxWidth: CGFloat = 620

    var body: some View {
        HStack(spacing: 12) {
            transportControls

            Spacer(minLength: 8)

            nowPlaying
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)

            Spacer(minLength: 8)

            utilityControls
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .frame(height: barHeight)
        .modifier(FloatingPlayerGlassSurface())
    }

    private var transportControls: some View {
        HStack(spacing: 13) {
            PlayerIconButton(
                systemName: "shuffle",
                isActive: audioPlayer.isShuffleEnabled,
                usesSecondaryInactiveColor: true,
                bounceEffectValue: audioPlayer.isShuffleEnabled
            ) {
                audioPlayer.toggleShuffle()
            }
            .help(settings.text(.shuffle))
            .accessibilityLabel(settings.text(.shuffle))
            PlayerIconButton(systemName: "backward.fill", symbolEffectValue: previousButtonWiggleID) {
                previousButtonWiggleID += 1
                audioPlayer.previous()
            }
            .help(settings.text(.previous))
            .accessibilityLabel(settings.text(.previous))
            Button(action: audioPlayer.togglePlayPause) {
                Image(systemName: audioPlayer.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.snappy(duration: 0.18), value: audioPlayer.isPlaying)
            }
            .buttonStyle(MintPlainIconButtonStyle())
            .help(settings.text(audioPlayer.isPlaying ? .pause : .play))
            .accessibilityLabel(settings.text(audioPlayer.isPlaying ? .pause : .play))
            PlayerIconButton(systemName: "forward.fill", symbolEffectValue: nextButtonWiggleID) {
                nextButtonWiggleID += 1
                audioPlayer.next()
            }
            .help(settings.text(.next))
            .accessibilityLabel(settings.text(.next))
            PlayerIconButton(
                systemName: "repeat",
                isActive: audioPlayer.isRepeatEnabled,
                usesSecondaryInactiveColor: true,
                bounceEffectValue: audioPlayer.isRepeatEnabled
            ) {
                audioPlayer.toggleRepeat()
            }
            .help(settings.text(.repeatMode))
            .accessibilityLabel(settings.text(.repeatMode))
        }
    }

    @ViewBuilder
    private var nowPlaying: some View {
        if let currentSong = audioPlayer.currentSong {
            HStack(alignment: .center, spacing: 12) {
                artwork(for: currentSong)

                VStack(alignment: .leading, spacing: 3) {
                    Text(currentSong.title)
                        .font(.callout.weight(.bold))
                        .lineLimit(1)

                    Text(settings.songSubtitle(artist: currentSong.artist, album: currentSong.album))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    PlaybackProgressView(player: audioPlayer, songID: currentSong.id, style: .bar)
                        .id(currentSong.id)
                        .padding(.top, 2)
                }
                .frame(minWidth: infoMinWidth, idealWidth: infoIdealWidth, maxWidth: infoMaxWidth, alignment: .leading)
            }
            .background {
                NowPlayingSongContextMenuInstaller(
                    song: currentSong,
                    playlists: musicLibrary.playlists,
                    settings: settings,
                    onAddToPlaylist: { songs, playlistId in
                        musicLibrary.addSongsToPlaylist(songs, playlistId: playlistId)
                    },
                    onBlockSongs: { ids in
                        musicLibrary.blockSongs(withIds: ids)
                    }
                )
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                    Image(systemName: "music.note")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: artworkSize, height: artworkSize)

                VStack(alignment: .leading, spacing: 3) {
                    Text(settings.text(.notPlaying))
                        .font(.callout.weight(.bold))
                        .lineLimit(1)
                    Text(settings.text(.chooseSong))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    PlaybackProgressView(player: audioPlayer, songID: nil, style: .bar)
                        .opacity(0.45)
                        .padding(.top, 2)
                }
                .frame(minWidth: infoMinWidth, idealWidth: infoIdealWidth, maxWidth: infoMaxWidth, alignment: .leading)
            }
        }
    }

    private var utilityControls: some View {
        HStack(spacing: 14) {
            PlayerIconButton(
                systemName: currentSongIsFavorite ? "heart.fill" : "heart",
                isDisabled: audioPlayer.currentSong == nil,
                bounceEffectValue: currentSongIsFavorite
            ) {
                toggleCurrentSongFavorite()
            }
            .help(currentSongIsFavorite ? settings.text(.removeFromFavorites) : settings.text(.addToFavorites))
            .accessibilityLabel(currentSongIsFavorite ? settings.text(.removeFromFavorites) : settings.text(.addToFavorites))

            Button(action: { isQueuePresented.toggle() }) {
                Image(systemName: "list.bullet")
                    .font(.system(size: 17, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(MintPlainIconButtonStyle(isActive: isQueuePresented))
            .help(settings.text(.playbackQueue))
            .accessibilityLabel(settings.text(.playbackQueue))
            .popover(isPresented: $isQueuePresented, arrowEdge: .bottom) {
                QueueView(isVisible: $isQueuePresented)
                    .frame(width: 380, height: 520)
            }
            Button(action: { isVolumePresented.toggle() }) {
                Image(systemName: volumeIcon)
                    .font(.system(size: 18, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .frame(width: 24, height: 24)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.snappy(duration: 0.18), value: volumeIcon)
            }
            .buttonStyle(MintPlainIconButtonStyle(isActive: isVolumePresented))
            .help(settings.text(.volume))
            .accessibilityLabel(settings.text(.volume))
            .popover(isPresented: $isVolumePresented, arrowEdge: .bottom) {
                volumeControl
                    .frame(width: 220, height: 24)
                    .padding(14)
            }
        }
    }

    private var volumeControl: some View {
        HStack(spacing: 10) {
            Image(systemName: volumeIcon)
                .font(.system(size: 15, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 24)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy(duration: 0.18), value: volumeIcon)

            Slider(
                value: Binding(
                    get: { audioPlayer.volumeSliderValue },
                    set: { audioPlayer.setVolumeFromSlider($0) }
                ),
                in: 0...1
            )
            .controlSize(.small)
            .accessibilityLabel(settings.text(.volume))
            .tint(Color.primary)
            .frame(maxWidth: .infinity)
        }
    }

    private var volumeIcon: String {
        switch audioPlayer.volume {
        case 0:
            return "speaker.slash.fill"
        case ..<0.35:
            return "speaker.wave.1.fill"
        case ..<0.7:
            return "speaker.wave.2.fill"
        default:
            return "speaker.wave.3.fill"
        }
    }

    private var currentSongIsFavorite: Bool {
        guard let song = audioPlayer.currentSong else { return false }
        return musicLibrary.song(withId: song.id)?.isFavorite ?? song.isFavorite
    }

    private func artwork(for song: Song) -> some View {
        Button(action: presentLyrics) {
            ArtworkImage(path: song.coverPath, cornerRadius: 8, targetSize: CGSize(width: artworkSize, height: artworkSize))
                .frame(width: artworkSize, height: artworkSize)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(MintContentButtonStyle(cornerRadius: 8, hoverOutset: 0))
        .help(settings.text(.showLyrics))
        .accessibilityLabel(settings.text(.showLyrics))
    }

    private func presentLyrics() {
        isQueuePresented = false
        isVolumePresented = false
        onArtworkClick()
    }

    private func toggleCurrentSongFavorite() {
        guard let song = audioPlayer.currentSong else { return }
        musicLibrary.toggleFavorite(for: song.id)
    }
}

private struct NowPlayingSongContextMenuInstaller: NSViewRepresentable {
    let song: Song
    let playlists: [Playlist]
    let settings: SettingsManager
    let onAddToPlaylist: ([Song], UUID) -> Void
    let onBlockSongs: (Set<Song.ID>) -> Void

    func makeNSView(context: Context) -> MenuInstallerView {
        MenuInstallerView()
    }

    func updateNSView(_ nsView: MenuInstallerView, context: Context) {
        nsView.configure(
            song: song,
            playlists: playlists,
            settings: settings,
            onAddToPlaylist: onAddToPlaylist,
            onBlockSongs: onBlockSongs
        )
    }

    final class MenuInstallerView: NSView {
        private var controller: SongContextMenuController?
        private var installedMenu: NSMenu?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            installMenu()
        }

        func configure(
            song: Song,
            playlists: [Playlist],
            settings: SettingsManager,
            onAddToPlaylist: @escaping ([Song], UUID) -> Void,
            onBlockSongs: @escaping (Set<Song.ID>) -> Void
        ) {
            let controller = SongContextMenuController(
                songs: [song],
                playlists: playlists,
                settings: settings,
                enabledActions: .nowPlayingActions,
                onAddToPlaylist: onAddToPlaylist,
                onBlockSongs: onBlockSongs
            )

            self.controller = controller
            installedMenu = controller.makeMenu()
            installMenu()
        }

        private func installMenu() {
            guard let superview else { return }
            superview.menu = installedMenu
        }
    }
}

private struct FloatingPlayerGlassSurface: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 25, style: .continuous)

    func body(content: Content) -> some View {
        GlassEffectContainer {
            content
                .contentShape(shape)
                .glassEffect(.regular.interactive(), in: shape)
                .overlay {
                    shape
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.18), radius: 22, x: 0, y: 14)
        }
    }
}

private struct PlayerIconButton: View {
    let systemName: String
    var isActive = false
    var isDisabled = false
    var usesSecondaryInactiveColor = false
    var symbolEffectValue = 0
    var bounceEffectValue = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .frame(width: 22, height: 24)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy(duration: 0.18), value: systemName)
                .symbolEffect(.wiggle, value: symbolEffectValue)
                .symbolEffect(.bounce, value: bounceEffectValue)
        }
        .buttonStyle(
            PlayerBarIconButtonStyle(
                isActive: isActive,
                inactiveColor: usesSecondaryInactiveColor ? .secondary : .primary
            )
        )
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.38 : 1)
    }
}

private struct PlayerBarIconButtonStyle: ButtonStyle {
    let isActive: Bool
    let inactiveColor: Color
    private let hoverSize: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        ButtonBody(
            configuration: configuration,
            isActive: isActive,
            inactiveColor: inactiveColor,
            hoverSize: hoverSize
        )
    }

    private struct ButtonBody: View {
        let configuration: Configuration
        let isActive: Bool
        let inactiveColor: Color
        let hoverSize: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reducesMotion
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(isActive ? Color.primary : inactiveColor)
                .background {
                    if configuration.isPressed {
                        Circle().fill(isActive ? MintTheme.activePressedFill : MintTheme.pressedFill)
                            .frame(width: hoverSize, height: hoverSize)
                    } else if isHovered {
                        Circle().fill(isActive ? MintTheme.activeHoverFill : MintTheme.hoverFill)
                            .frame(width: hoverSize, height: hoverSize)
                    } else if isActive {
                        Circle().fill(MintTheme.activeFill)
                            .frame(width: hoverSize, height: hoverSize)
                    }
                }
                .scaleEffect(configuration.isPressed && !reducesMotion ? 0.92 : 1)
                .opacity(configuration.isPressed ? 0.78 : 1)
                .contentShape(Circle())
                .animation(reducesMotion ? nil : .snappy(duration: 0.16), value: isHovered)
                .animation(reducesMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
                .animation(reducesMotion ? nil : .snappy(duration: 0.18), value: isActive)
                .onHover { isHovered = $0 }
        }
    }
}
