import SwiftUI

struct HomeWidgetArea: View {
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    let sideInset: CGFloat
    let suggestedSong: Song?
    let onShowLyrics: () -> Void

    static let cardSpacing: CGFloat = 16
    static let heroHeight: CGFloat = 166
    static let quickActionWidth: CGFloat = 166
    static let quickActionHeight: CGFloat = 75
    static let wideWidgetWidth: CGFloat = 348
    static let fullStripWidth: CGFloat = quickActionWidth + cardSpacing + wideWidgetWidth + cardSpacing + wideWidgetWidth

    static func contentWidth(for availableWidth: CGFloat) -> CGFloat {
        min(max(availableWidth, 0), fullStripWidth)
    }

    var body: some View {
        let reducesMotion = reducesMotion

        ScrollView(.horizontal) {
            HStack(spacing: Self.cardSpacing) {
                quickActionsSlot
                    .zIndex(0)
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        Self.applyHorizontalStackTransition(
                            to: content,
                            phase: phase,
                            tuckDirection: .trailing,
                            reducesMotion: reducesMotion
                        )
                    }

                listeningSlot
                    .zIndex(1)
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        Self.applyHorizontalStackTransition(
                            to: content,
                            phase: phase,
                            tuckDirection: .none,
                            reducesMotion: reducesMotion
                        )
                    }

                upNextSlot
                    .zIndex(0)
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        Self.applyHorizontalStackTransition(
                            to: content,
                            phase: phase,
                            tuckDirection: .leading,
                            reducesMotion: reducesMotion
                        )
                    }
            }
            .scrollTargetLayout()
            .frame(height: Self.heroHeight)
        }
        .contentMargins(.horizontal, sideInset, for: .scrollContent)
        .contentMargins(.vertical, 6, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .frame(maxWidth: .infinity, minHeight: Self.heroHeight + 12, maxHeight: Self.heroHeight + 12)
    }

    private enum StackTuckDirection: Sendable {
        case leading
        case trailing
        case none
    }

    nonisolated private static func applyHorizontalStackTransition(
        to content: EmptyVisualEffect,
        phase: ScrollTransitionPhase,
        tuckDirection: StackTuckDirection,
        reducesMotion: Bool
    ) -> some VisualEffect {
        let progress = abs(phase.value)
        let scale = reducesMotion ? 1 : max(0.90, 1 - progress * 0.10)
        let opacity = max(0.58, 1 - progress * 0.42)

        // Tuck leading and trailing overflow widgets slightly beneath the center widget.
        let tuckOffset: CGFloat
        if reducesMotion {
            tuckOffset = 0
        } else {
            switch tuckDirection {
            case .leading:
                tuckOffset = phase.value > 0 ? -phase.value * 28 : 0
            case .trailing:
                tuckOffset = phase.value < 0 ? -phase.value * 28 : 0
            case .none:
                tuckOffset = 0
            }
        }

        return content
            .scaleEffect(scale)
            .opacity(opacity)
            .offset(x: tuckOffset)
    }

    private var quickActionsSlot: some View {
        VStack(spacing: Self.cardSpacing) {
            widgetCard(titleKey: .favorites, cornerRadius: 20) {
                HomeQuickActionWidget(kind: .favorites)
            }
            .frame(width: Self.quickActionWidth, height: Self.quickActionHeight)

            widgetCard(titleKey: .shuffle, cornerRadius: 20) {
                HomeQuickActionWidget(kind: .shuffle)
            }
            .frame(width: Self.quickActionWidth, height: Self.quickActionHeight)
        }
        .frame(width: Self.quickActionWidth, height: Self.heroHeight)
    }

    private var listeningSlot: some View {
        widgetCard(titleKey: .resumePlayback) {
            HomeListeningWidget(suggestedSong: suggestedSong, onShowLyrics: onShowLyrics)
        }
        .frame(width: Self.wideWidgetWidth, height: Self.heroHeight)
    }

    private var upNextSlot: some View {
        widgetCard(titleKey: .upNext) {
            HomeUpNextWidget()
        }
        .frame(width: Self.wideWidgetWidth, height: Self.heroHeight)
    }

    private func widgetCard<Content: View>(
        titleKey: L10n.Key,
        cornerRadius: CGFloat = 20,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(settings.text(titleKey))
    }
}

private enum HomeQuickActionKind {
    case favorites
    case shuffle

    var titleKey: L10n.Key {
        switch self {
        case .favorites: return .favorites
        case .shuffle: return .shuffle
        }
    }

    var symbolName: String {
        switch self {
        case .favorites: return "heart"
        case .shuffle: return "shuffle"
        }
    }
}

private struct HomeQuickActionWidget: View {
    @EnvironmentObject private var audioPlayer: AudioPlayer
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager

    let kind: HomeQuickActionKind

    private var songs: [Song] {
        kind == .favorites ? musicLibrary.favoriteSongs : musicLibrary.songs
    }

    private var detail: String {
        if songs.isEmpty {
            return settings.text(kind == .favorites ? .noFavoriteSongs : .noSongsYet)
        }
        return kind == .favorites
            ? settings.favoriteWidgetCount(songs.count)
            : settings.shuffleWidgetCount(songs.count)
    }

    private var helpText: String {
        if songs.isEmpty { return detail }
        return settings.text(kind == .favorites ? .favoriteWidgetSubtitle : .shuffleWidgetSubtitle)
    }

    var body: some View {
        Button {
            if kind == .favorites {
                audioPlayer.play(songs: songs)
            } else {
                audioPlayer.shuffle(songs: songs)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: kind.symbolName)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(kind == .favorites && !songs.isEmpty ? Color.accentColor : Color.primary)
                    .frame(width: 40, height: 40)
                    .background(Color.primary.opacity(0.08), in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.text(kind.titleKey))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .buttonStyle(MintContentButtonStyle(cornerRadius: 20, hoverOutset: 0))
        .disabled(songs.isEmpty)
        .opacity(songs.isEmpty ? 0.55 : 1)
        .help(helpText)
    }
}

private struct HomeListeningWidget: View {
    @EnvironmentObject private var audioPlayer: AudioPlayer
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var pausedTime: TimeInterval = 0
    @State private var showsLyrics = false

    let suggestedSong: Song?
    let onShowLyrics: () -> Void

    private let mediaBoxSize: CGFloat = 134

    private var song: Song? {
        musicLibrary.songs.isEmpty ? nil : (audioPlayer.currentSong ?? suggestedSong)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                if showsLyrics {
                    HomeLyricsWidget(
                        onShowLyrics: onShowLyrics,
                        cornerRadius: 11,
                        isCompact: true
                    )
                    .transition(reducesMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
                } else {
                    ArtworkImage(
                        path: song?.coverPath,
                        cornerRadius: 11,
                        targetSize: CGSize(width: mediaBoxSize, height: mediaBoxSize),
                        crossfadeChanges: true
                    )
                    .shadow(color: .black.opacity(0.24), radius: 14, x: 0, y: 6)
                    .accessibilityHidden(true)
                    .transition(reducesMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
                }
            }
            .frame(width: mediaBoxSize, height: mediaBoxSize)
            .animation(reducesMotion ? nil : .smooth(duration: 0.24), value: showsLyrics)

            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(song?.title ?? settings.text(.resumePlayback))
                        .font(.system(size: 18.5, weight: .semibold))
                        .lineLimit(2)
                    Text(song.map { settings.songSubtitle(artist: $0.artist, album: $0.album) } ?? settings.text(.noSongsYet))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    Button {
                        guard let song else { return }
                        if audioPlayer.isPlaying {
                            audioPlayer.next()
                        } else if audioPlayer.currentSong != nil {
                            audioPlayer.resume()
                        } else {
                            audioPlayer.play(song: song, in: musicLibrary.songs)
                        }
                    } label: {
                        ZStack {
                            HStack(spacing: 6) {
                                Image(systemName: audioPlayer.isPlaying ? "forward.fill" : "play.fill")
                                    .font(.system(size: 15))
                                    .frame(width: 16, height: 16)
                                Text(buttonTitle)
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .id(buttonTitle)
                            .transition(.blurReplace)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38)
                        .background(Color.primary.opacity(0.10), in: Capsule())
                        .animation(reducesMotion ? nil : .easeInOut(duration: 0.22), value: buttonTitle)
                    }
                    .buttonStyle(MintContentButtonStyle(cornerRadius: 19, hoverOutset: 0))
                    .disabled(song == nil || musicLibrary.songs.isEmpty)
                    .help(song == nil ? settings.text(.noSongsYet) : (audioPlayer.isPlaying ? buttonTitle : playbackCaption))
                    .accessibilityLabel(buttonTitle)

                    Button {
                        withAnimation(reducesMotion ? nil : .smooth(duration: 0.24)) {
                            showsLyrics.toggle()
                        }
                    } label: {
                        Image(systemName: showsLyrics ? "opticaldisc" : "text.quote")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(showsLyrics ? Color.accentColor : Color.primary.opacity(0.85))
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 38, height: 38)
                            .background(
                                showsLyrics ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.08),
                                in: Circle()
                            )
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        showsLyrics ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                                        lineWidth: 1
                                    )
                            }
                    }
                    .buttonStyle(MintContentButtonStyle(cornerRadius: 19, hoverOutset: 0))
                    .help(settings.text(showsLyrics ? .showArtwork : .showLyrics))
                    .accessibilityLabel(settings.text(showsLyrics ? .showArtwork : .showLyrics))
                    .accessibilityAddTraits(showsLyrics ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity, minHeight: mediaBoxSize, maxHeight: mediaBoxSize, alignment: .topLeading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            if let coverPath = song?.coverPath, !coverPath.isEmpty {
                ArtworkImage(
                    path: coverPath,
                    cornerRadius: 0,
                    targetSize: CGSize(width: 160, height: 160),
                    crossfadeChanges: true
                )
                .scaleEffect(1.3)
                .blur(radius: 36)
                .opacity(0.14)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transaction { transaction in
                    if reducesMotion { transaction.disablesAnimations = true }
                }
            }
        }
        .onReceive(audioPlayer.progress.$time) { time in
            if !audioPlayer.isPlaying {
                pausedTime = time
            }
        }
        .onChange(of: audioPlayer.isPlaying) { _, isPlaying in
            if !isPlaying {
                pausedTime = audioPlayer.progress.time
            }
        }
    }

    private var buttonTitle: String {
        settings.text(audioPlayer.isPlaying ? .next : .resumePlayback)
    }

    private var playbackCaption: String {
        if audioPlayer.isPlaying { return settings.text(.nowPlaying) }
        if audioPlayer.currentSong == nil || pausedTime >= audioPlayer.duration { return settings.text(.startListening) }
        let seconds = Int(max(pausedTime, 0))
        let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
        return settings.text(.resumeFromTime, time)
    }
}
