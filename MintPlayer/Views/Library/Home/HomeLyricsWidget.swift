import SwiftUI

struct HomeLyricsWidget: View {
    let onShowLyrics: () -> Void
    var topContentInset: CGFloat = 0
    var cornerRadius: CGFloat = 20
    var isCompact: Bool = false

    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(SettingsManager.self) private var settings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    @State private var lyricsState: LyricsLoadState = .loading
    @State private var loadedRequest: LyricsRequest?

    var body: some View {
        LyricsPlaybackFollower(lines: syncedLines, player: audioPlayer) { activeLineIndex in
            lyricsButton(activeLineIndex: activeLineIndex)
        }
        .task(id: lyricsRequest) {
            guard let song = audioPlayer.currentSong, let request = lyricsRequest else {
                lyricsState = .loading
                loadedRequest = nil
                return
            }
            let fileURL = settings.lyricsFileURL(for: song)
            let result = await LyricsService.loadLyrics(
                for: song,
                fileURL: fileURL,
                timingOffset: request.offset,
                encoding: request.encoding
            )
            guard !Task.isCancelled else { return }
            lyricsState = result
            loadedRequest = request
        }
    }

    private func lyricsButton(activeLineIndex: Int?) -> some View {
        Button(action: onShowLyrics) {
            content(activeLineIndex: activeLineIndex)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    GeometryReader { geometry in
                        ArtworkImage(
                            path: audioPlayer.currentSong?.coverPath,
                            cornerRadius: 0,
                            targetSize: geometry.size,
                            crossfadeChanges: true
                        )
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .scaleEffect(1.2)
                        .blur(radius: 18)
                        .overlay(backgroundOverlay)
                        .clipped()
                        .transaction { transaction in
                            if reducesMotion { transaction.disablesAnimations = true }
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
                .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .buttonStyle(MintContentButtonStyle(cornerRadius: cornerRadius, hoverOutset: 0))
        .disabled(audioPlayer.currentSong == nil)
        .help(settings.text(.showFullScreenLyrics))
        .accessibilityLabel(settings.text(.showFullScreenLyrics))
        .accessibilityValue(lyricsAccessibilityValue(activeLineIndex: activeLineIndex))
    }

    private var syncedLines: [LyricLine] {
        guard loadedRequest == lyricsRequest, case .synced(let lines) = lyricsState else { return [] }
        return lines
    }

    @ViewBuilder
    private func content(activeLineIndex: Int?) -> some View {
        if audioPlayer.currentSong == nil {
            message(title: settings.text(.lyrics), detail: settings.text(.lyricsWidgetIdle))
        } else if loadedRequest != lyricsRequest {
            loading
        } else {
            switch lyricsState {
            case .loading:
                loading
            case .synced(let lines):
                if lines.count <= 2, !lines.contains(where: \.isInterlude) {
                    VStack(spacing: isCompact ? 4 : 6) {
                        ForEach(lines) { line in
                            Text(line.text)
                                .font(.system(size: isCompact ? 11.5 : 13, weight: .semibold))
                                .foregroundStyle(lyricsForeground.opacity(0.9))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                    }
                    .padding(.horizontal, isCompact ? 10 : 16)
                    .padding(.top, topContentInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    SyncedLyricsView(lines: lines, activeLineIndex: activeLineIndex, style: .widget)
                        .padding(.horizontal, isCompact ? 10 : 16)
                        .padding(.top, topContentInset)
                        .mask { edgeFade }
                }
            case .plainText(let lines):
                if lines.isEmpty {
                    message(title: settings.text(.noLyrics))
                } else {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: isCompact ? 6 : 10) {
                            ForEach(lines.enumerated(), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: isCompact ? 10.5 : 12, weight: .semibold))
                                    .foregroundStyle(lyricsForeground.opacity(0.78))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(isCompact ? 10 : 16)
                    }
                    .scrollIndicators(.hidden)
                    .mask { edgeFade }
                }
            case .missing:
                message(title: settings.text(.noLyrics))
            case .failed(let detail):
                message(title: settings.text(.lyricsUnavailable), detail: detail)
            }
        }
    }

    private var loading: some View {
        ProgressView(settings.text(.lyricsLoading))
            .controlSize(.small)
            .font(.caption)
            .foregroundStyle(lyricsForeground.opacity(0.85))
    }

    private var backgroundOverlay: Color {
        colorScheme == .dark ? .black.opacity(0.60) : .white.opacity(0.66)
    }

    private var lyricsForeground: Color {
        colorScheme == .dark ? .white : .black
    }

    private func lyricsAccessibilityValue(activeLineIndex: Int?) -> String {
        guard audioPlayer.currentSong != nil else { return settings.text(.lyricsWidgetIdle) }
        guard loadedRequest == lyricsRequest else { return settings.text(.lyricsLoading) }
        switch lyricsState {
        case .loading: return settings.text(.lyricsLoading)
        case .synced(let lines):
            guard let activeLineIndex, lines.indices.contains(activeLineIndex) else { return settings.text(.lyrics) }
            return lines[activeLineIndex].text
        case .plainText(let lines): return lines.first ?? settings.text(.noLyrics)
        case .missing: return settings.text(.noLyrics)
        case .failed: return settings.text(.lyricsUnavailable)
        }
    }

    private var edgeFade: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .white, location: 0.14),
            .init(color: .white, location: 0.86),
            .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }

    @ViewBuilder
    private func message(title: String, detail: String? = nil) -> some View {
        let label = VStack(spacing: isCompact ? 5 : 8) {
            Image(systemName: "text.quote")
                .font(.system(size: isCompact ? 16 : 20))
                .accessibilityHidden(true)
            Text(title)
                .font(isCompact ? .subheadline.weight(.semibold) : .headline)
            if let detail {
                Text(detail)
                    .font(isCompact ? .caption2 : .caption)
                    .foregroundStyle(lyricsForeground.opacity(0.78))
                    .lineLimit(isCompact ? 2 : 3)
            }
        }
        .foregroundStyle(lyricsForeground)
        .multilineTextAlignment(.center)
        .padding(isCompact ? 10 : 16)
        .accessibilityElement(children: .combine)

        if let detail {
            label.help(detail)
        } else {
            label
        }
    }

    private struct LyricsRequest: Hashable {
        let songID: Song.ID
        let path: String
        let offset: TimeInterval
        let encoding: LyricsTextEncoding
        let language: AppLanguage
    }

    private var lyricsRequest: LyricsRequest? {
        guard let song = audioPlayer.currentSong else { return nil }
        return LyricsRequest(
            songID: song.id,
            path: settings.lyricsFileURL(for: song)?.path ?? song.path,
            offset: settings.lyricsTimingOffset(for: song),
            encoding: settings.lyricsEncoding(for: song),
            language: settings.effectiveLanguage
        )
    }
}
