import SwiftUI
import AppKit
import QuartzCore
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

struct LyricsOverlayView: View {
    let song: Song
    var extendsBackgroundIntoSafeArea = true
    let onClose: () -> Void

    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(SettingsManager.self) private var settings
    @Environment(\.colorScheme) private var colorScheme

    @State private var lyricsState: LyricsLoadState = .loading
    @State private var loadedLyricsSource: String?
    @State private var lyricsReloadGeneration = 0
    @State private var previousButtonWiggleID = 0
    @State private var nextButtonWiggleID = 0
    @State private var isLyricsFileImporterPresented = false

    private let artworkMaxSize: CGFloat = 400
    private let lyricsColumnWidth: CGFloat = 780

    var body: some View {
        GeometryReader { geometry in
            let layout = LyricsOverlayLayout(
                size: geometry.size,
                maximumArtworkSize: artworkMaxSize,
                maximumLyricsWidth: lyricsColumnWidth
            )

            mainContent(layout: layout)
        }
        .background {
            StaticLyricsBackground(coverPath: song.coverPath)
                .overlay {
                    Color.black.opacity(colorScheme == .dark ? 0.28 : 0.18)
                }
                .ignoresSafeArea(edges: extendsBackgroundIntoSafeArea ? .all : [])
        }
        .contentShape(Rectangle())
        .task(id: lyricsRequest) {
            let song = song
            let fileURL = settings.lyricsFileURL(for: song)
            let offset = settings.lyricsTimingOffset(for: song)
            let encoding = settings.lyricsEncoding(for: song)
            let source = lyricsSource
            if loadedLyricsSource != source { lyricsState = .loading }
            let result = await LyricsService.loadLyrics(for: song, fileURL: fileURL, timingOffset: offset, encoding: encoding)
            guard !Task.isCancelled else { return }
            lyricsState = result
            loadedLyricsSource = source
        }
        .overlay(alignment: .top) { PlaybackErrorView().padding().frame(maxWidth: 760) }
        .fileImporter(
            isPresented: $isLyricsFileImporterPresented,
            allowedContentTypes: [UTType(filenameExtension: "lrc") ?? .plainText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            settings.updateLyricsFile(url, for: song)
            lyricsReloadGeneration += 1
        }
        .onExitCommand {
            onClose()
        }
    }

    private func mainContent(layout: LyricsOverlayLayout) -> some View {
        HStack(alignment: .top, spacing: layout.columnSpacing) {
            songInfo(
                maximumArtworkSize: layout.maximumArtworkSize,
                verticalSpacing: layout.leftPanelSpacing
            )
                .frame(
                    width: layout.leftPanelWidth,
                    height: layout.contentHeight,
                    alignment: layout.leftPanelAlignment
                )
                .offset(y: layout.leftPanelOffsetY)

            lyricsContent
                .frame(width: layout.lyricsWidth, height: layout.contentHeight, alignment: .top)
        }
        .frame(height: layout.contentHeight, alignment: .top)
        .padding(.horizontal, layout.horizontalInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func songInfo(maximumArtworkSize: CGFloat, verticalSpacing: CGFloat) -> some View {
        songInfoContent(artworkSize: maximumArtworkSize, verticalSpacing: verticalSpacing)
    }

    private func songInfoContent(artworkSize: CGFloat, verticalSpacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: verticalSpacing) {
            ArtworkImage(
                path: song.coverPath,
                cornerRadius: 24,
                targetSize: CGSize(width: artworkSize, height: artworkSize),
                crossfadeChanges: true
            )
                .shadow(color: .black.opacity(0.22), radius: 24, x: 0, y: 16)
            .frame(width: artworkSize, height: artworkSize)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                Text(song.title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.75)
                    .allowsTightening(true)

                Text(settings.songSubtitle(artist: song.artist, album: song.album))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.75)
                    .allowsTightening(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)

            PlaybackProgressView(player: audioPlayer, songID: song.id, style: .lyrics)
                .id(song.id)
                .fixedSize(horizontal: false, vertical: true)

            playbackControls
                .fixedSize(horizontal: false, vertical: true)

            lyricsOptions
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private struct LyricsRequest: Hashable {
        let songID: Song.ID
        let path: String
        let offset: TimeInterval
        let reloadGeneration: Int
        let language: AppLanguage
        let encoding: LyricsTextEncoding
    }

    private var lyricsRequest: LyricsRequest {
        LyricsRequest(songID: song.id, path: settings.lyricsFileURL(for: song)?.path ?? song.path,
                      offset: settings.lyricsTimingOffset(for: song), reloadGeneration: lyricsReloadGeneration,
                      language: settings.effectiveLanguage, encoding: settings.lyricsEncoding(for: song))
    }

    private var lyricsSource: String {
        song.id.uuidString + (settings.lyricsFileURL(for: song)?.path ?? song.path)
    }

    private var lyricsOptions: some View {
        let timingOffset = settings.lyricsTimingOffset(for: song)
        let encodingBinding = Binding<LyricsTextEncoding>(
            get: { settings.lyricsEncoding(for: song) },
            set: { settings.updateLyricsEncoding($0, for: song) }
        )

        return Menu {
            Button(settings.text(.chooseLyricsFile), systemImage: "folder") {
                isLyricsFileImporterPresented = true
            }
            Button(settings.text(.lyricsReload), systemImage: "arrow.clockwise") {
                lyricsReloadGeneration += 1
            }
            if settings.lyricsFileURL(for: song) != nil {
                Button(settings.text(.useMatchingLyrics), systemImage: "doc.text") {
                    settings.updateLyricsFile(nil, for: song)
                }
            }

            Menu(settings.text(.lyricsEncoding), systemImage: "textformat") {
                Picker(settings.text(.lyricsEncoding), selection: encodingBinding) {
                    ForEach(LyricsTextEncoding.allCases, id: \.self) { encoding in
                        Text(settings.text(encoding.titleKey))
                            .tag(encoding)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Divider()

            Button(settings.text(.lyricsEarlier), systemImage: "arrow.left") {
                settings.updateLyricsTimingOffset(timingOffset - 0.5, for: song)
            }
            .disabled(timingOffset <= -60)

            Button(settings.text(.lyricsLater), systemImage: "arrow.right") {
                settings.updateLyricsTimingOffset(timingOffset + 0.5, for: song)
            }
            .disabled(timingOffset >= 60)

            Button(settings.text(.resetLyricsTiming), systemImage: "arrow.counterclockwise") {
                settings.updateLyricsTimingOffset(0, for: song)
            }
            .disabled(timingOffset == 0)

            Text(settings.text(.lyricsTimingValue, timingOffset))
        } label: {
            Label(settings.text(.lyricsOptions), systemImage: "text.badge.gearshape")
                .font(.system(size: NSFont.systemFontSize, weight: .semibold))
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .fixedSize()
    }

    private var playbackControls: some View {
        HStack(spacing: 0) {
            Button {
                audioPlayer.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .symbolEffect(.bounce, value: audioPlayer.isShuffleEnabled)
            }
            .buttonStyle(PlaybackToggleButtonStyle(isActive: audioPlayer.isShuffleEnabled))
            .help(settings.text(.shuffle))
            .accessibilityLabel(settings.text(.shuffle))
            .accessibilityAddTraits(audioPlayer.isShuffleEnabled ? .isSelected : [])

            Spacer(minLength: 24)

            Button {
                previousButtonWiggleID += 1
                audioPlayer.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 27, weight: .semibold))
                    .frame(width: 58, height: 58)
                    .contentShape(Circle())
                    .symbolEffect(.wiggle, value: previousButtonWiggleID)
            }
            .buttonStyle(MintPlainIconButtonStyle(hoverSize: CGSize(width: 58, height: 58)))
            .help(settings.text(.previous))
            .accessibilityLabel(settings.text(.previous))

            Spacer(minLength: 24)

            Button(action: audioPlayer.togglePlayPause) {
                Image(systemName: audioPlayer.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34, weight: .bold))
                    .frame(width: 43, height: 43)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.snappy(duration: 0.18), value: audioPlayer.isPlaying)
            }
            .buttonStyle(MintPlainIconButtonStyle(hoverSize: CGSize(width: 58, height: 58)))
            .help(audioPlayer.isPlaying ? settings.text(.pause) : settings.text(.play))
            .accessibilityLabel(audioPlayer.isPlaying ? settings.text(.pause) : settings.text(.play))

            Spacer(minLength: 24)

            Button {
                nextButtonWiggleID += 1
                audioPlayer.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 27, weight: .semibold))
                    .frame(width: 58, height: 58)
                    .contentShape(Circle())
                    .symbolEffect(.wiggle, value: nextButtonWiggleID)
            }
            .buttonStyle(MintPlainIconButtonStyle(hoverSize: CGSize(width: 58, height: 58)))
            .help(settings.text(.next))
            .accessibilityLabel(settings.text(.next))

            Spacer(minLength: 24)

            Button {
                audioPlayer.toggleRepeat()
            } label: {
                Image(systemName: "repeat")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .symbolEffect(.bounce, value: audioPlayer.isRepeatEnabled)
            }
            .buttonStyle(PlaybackToggleButtonStyle(isActive: audioPlayer.isRepeatEnabled))
            .help(settings.text(.repeatMode))
            .accessibilityLabel(settings.text(.repeatMode))
            .accessibilityAddTraits(audioPlayer.isRepeatEnabled ? .isSelected : [])
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var lyricsContent: some View {
        switch loadedLyricsSource == lyricsSource ? lyricsState : .loading {
        case .loading:
            ProgressView(settings.text(.lyricsLoading))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .synced(let lines):
            LyricsPlaybackFollower(lines: lines, player: audioPlayer) { activeLineIndex in
                SyncedLyricsView(lines: lines, activeLineIndex: activeLineIndex) { time in
                    guard audioPlayer.currentSong?.id == song.id else { return }
                    audioPlayer.seek(to: time)
                }
            }
        case .plainText(let lines):
            PlainLyricsView(lines: lines)
        case .missing:
            LyricsInfoStateView(
                title: settings.text(.noLyrics),
                detail: settings.text(.noLyricsFile)
            )
        case .failed(let message):
            LyricsInfoStateView(
                title: settings.text(.lyricsUnavailable),
                detail: message
            )
        }
    }
}

private struct LyricsOverlayLayout {
    let horizontalInset: CGFloat
    let columnSpacing: CGFloat
    let contentHeight: CGFloat
    let leftPanelWidth: CGFloat
    let leftPanelAlignment: Alignment
    let leftPanelOffsetY: CGFloat
    let leftPanelSpacing: CGFloat
    let lyricsWidth: CGFloat
    let maximumArtworkSize: CGFloat

    private static let minimumArtworkSize: CGFloat = 160
    private static let minimumLyricsWidth: CGFloat = 340

    init(size: CGSize, maximumArtworkSize: CGFloat, maximumLyricsWidth: CGFloat) {
        horizontalInset = max(44, min(74, size.width * 0.055))
        columnSpacing = min(max(34, size.width * 0.04), 78)
        leftPanelSpacing = max(10, min(22, size.height * 0.025))

        contentHeight = max(0, size.height)
        let availableWidth = max(0, size.width - horizontalInset * 2 - columnSpacing)
        let leftWidthBudget = max(Self.minimumArtworkSize, availableWidth - Self.minimumLyricsWidth)
        let proportionalLeftWidth = max(Self.minimumArtworkSize, availableWidth * 0.39)
        leftPanelWidth = min(maximumArtworkSize, leftWidthBudget, proportionalLeftWidth)
        lyricsWidth = min(maximumLyricsWidth, max(Self.minimumLyricsWidth, availableWidth - leftPanelWidth))

        leftPanelAlignment = .center
        leftPanelOffsetY = min(max(8, size.height * 0.014), 12)
        self.maximumArtworkSize = min(maximumArtworkSize, leftPanelWidth, max(Self.minimumArtworkSize, size.height - 235 - leftPanelSpacing * 4))
    }
}

private struct StaticLyricsBackground: View {
    let coverPath: String?
    @Environment(\.colorScheme) private var colorScheme
    private let artworkStore = ArtworkStore.shared
    @State private var image: NSImage?
    @State private var displayedCacheKey: String?
    @State private var previousImage: NSImage?
    @State private var showsPreviousImage = false

    private let imageTransitionDuration: TimeInterval = 0.36

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Rectangle()
                    .fill(Color(nsColor: .windowBackgroundColor))

                if let activeImage = currentDisplayedImage {
                    Image(nsImage: activeImage)
                        .resizable()
                        .scaledToFill()
                        .id(displayedCacheKey ?? cacheKey)
                }

                if let previousImage {
                    Image(nsImage: previousImage)
                        .resizable()
                        .scaledToFill()
                        .opacity(showsPreviousImage ? 1 : 0)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .animation(.easeInOut(duration: imageTransitionDuration), value: showsPreviousImage)
        .overlay {
            Color.black.opacity(colorScheme == .dark ? 0.10 : 0.04)
        }
        .overlay {
            LyricsBackgroundEdgeFade(colorScheme: colorScheme)
        }
        .task(id: cacheKey) {
            await loadImage(for: cacheKey)
        }
    }

    private var currentDisplayedImage: NSImage? {
        if displayedCacheKey == cacheKey, let image {
            return image
        }
        return LyricsBackdropCache.shared.cachedImage(for: coverPath, colorScheme: colorScheme) ?? image
    }

    private var cacheKey: String {
        "\(coverPath ?? "empty")|\(colorScheme == .dark ? "dark" : "light")|\(artworkStore.contentRevision)"
    }

    @MainActor
    private func loadImage(for requestedCacheKey: String) async {
        guard !Task.isCancelled, displayedCacheKey != requestedCacheKey else { return }

        if let cached = LyricsBackdropCache.shared.cachedImage(for: coverPath, colorScheme: colorScheme) {
            updateDisplayedImage(cached, cacheKey: requestedCacheKey)
            return
        }

        let loadedImage = await LyricsBackdropCache.shared.image(for: coverPath, colorScheme: colorScheme)
        guard !Task.isCancelled, cacheKey == requestedCacheKey else { return }
        updateDisplayedImage(loadedImage, cacheKey: requestedCacheKey)
    }

    @MainActor
    private func updateDisplayedImage(_ nextImage: NSImage?, cacheKey nextCacheKey: String) {
        guard displayedCacheKey != nextCacheKey else { return }

        if let image {
            previousImage = image
            showsPreviousImage = true
        } else {
            previousImage = nil
            showsPreviousImage = false
        }

        image = nextImage
        displayedCacheKey = nextCacheKey

        guard previousImage != nil else { return }

        withAnimation(.easeInOut(duration: imageTransitionDuration)) {
            showsPreviousImage = false
        } completion: {
            previousImage = nil
        }
    }
}

private struct LyricsBackgroundEdgeFade: View {
    let colorScheme: ColorScheme

    private var edgeColor: Color {
        colorScheme == .dark ? .black : .white
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [edgeColor.opacity(colorScheme == .dark ? 0.18 : 0.10), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 74)

                Spacer(minLength: 0)

                LinearGradient(
                    colors: [.clear, edgeColor.opacity(colorScheme == .dark ? 0.16 : 0.08)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 74)
            }
        }
        .allowsHitTesting(false)
    }
}

enum LyricsBackdropPrewarmer {
    @MainActor
    static func prewarm(coverPath: String?, colorScheme: ColorScheme = .dark) {
        LyricsBackdropCache.shared.prewarm(coverPath: coverPath, colorScheme: colorScheme)
    }
}

private final class LyricsBackdropCache {
    static let shared = LyricsBackdropCache()

    private let cache = NSCache<NSString, NSImage>()
    private var inFlight: [String: Task<NSImage, Never>] = [:]
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let pointSize = CGSize(width: 450, height: 450)
    private let scale: CGFloat = 1

    private init() {
        cache.countLimit = 4
        cache.totalCostLimit = 8 * 1024 * 1024
    }

    @MainActor
    func cachedImage(for coverPath: String?, colorScheme: ColorScheme) -> NSImage? {
        let key = cacheKey(path: coverPath, colorScheme: colorScheme)
        return cache.object(forKey: key as NSString)
    }

    @MainActor
    func prewarm(coverPath: String?, colorScheme: ColorScheme) {
        let key = cacheKey(path: coverPath, colorScheme: colorScheme)
        guard cache.object(forKey: key as NSString) == nil, inFlight[key] == nil else { return }
        Task { @MainActor in
            _ = await image(for: coverPath, colorScheme: colorScheme)
        }
    }

    @MainActor
    func image(for coverPath: String?, colorScheme: ColorScheme) async -> NSImage {
        let key = cacheKey(path: coverPath, colorScheme: colorScheme)
        if let cachedImage = cache.object(forKey: key as NSString) {
            return cachedImage
        }
        if let task = inFlight[key] { return await task.value }
        let task = Task<NSImage, Never> {
            await ArtworkStore.shared.performImageWork {
                self.renderBackdrop(path: coverPath, colorScheme: colorScheme)
            }
        }
        inFlight[key] = task
        let image = await task.value
        cache.setObject(image, forKey: key as NSString, cost: cost)
        inFlight[key] = nil
        return image
    }

    private var pixelSize: CGSize {
        CGSize(width: pointSize.width * scale, height: pointSize.height * scale)
    }

    private var cost: Int {
        Int(pixelSize.width * pixelSize.height * 4)
    }

    @MainActor
    private func cacheKey(path: String?, colorScheme: ColorScheme) -> String {
        "\(path ?? "empty")|\(colorScheme == .dark ? "dark" : "light")|\(ArtworkStore.shared.contentRevision)"
    }

    private func renderBackdrop(path: String?, colorScheme: ColorScheme) -> NSImage {
        let rect = CGRect(origin: .zero, size: pixelSize)
        let baseImage = sourceImage(path: path, extent: rect) ?? fallbackImage(extent: rect, colorScheme: colorScheme)
        let blurredImage = baseImage
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 22])
            .cropped(to: rect)
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.22,
                kCIInputContrastKey: 1.08,
                kCIInputBrightnessKey: colorScheme == .dark ? -0.06 : 0.02
            ])

        let overlayColor = colorScheme == .dark
            ? CIColor(red: 0.05, green: 0.045, blue: 0.04, alpha: 0.42)
            : CIColor(red: 0.98, green: 0.96, blue: 0.92, alpha: 0.28)
        let overlay = CIImage(color: overlayColor).cropped(to: rect)
        let finalImage = overlay.composited(over: blurredImage)

        guard let cgImage = context.createCGImage(finalImage, from: rect) else {
            return NSImage(size: pointSize)
        }

        return NSImage(cgImage: cgImage, size: pointSize)
    }

    private func sourceImage(path: String?, extent: CGRect) -> CIImage? {
        guard let path, !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path)
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(max(extent.width, extent.height))
        ] as CFDictionary

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else {
            return nil
        }

        return CIImage(cgImage: cgImage).scaledAndCropped(to: extent)
    }

    private func fallbackImage(extent: CGRect, colorScheme: ColorScheme) -> CIImage {
        let start = CGPoint(x: extent.minX, y: extent.maxY)
        let end = CGPoint(x: extent.maxX, y: extent.minY)
        let color0 = colorScheme == .dark
            ? CIColor(red: 0.08, green: 0.12, blue: 0.10, alpha: 1)
            : CIColor(red: 0.83, green: 0.96, blue: 0.88, alpha: 1)
        let color1 = colorScheme == .dark
            ? CIColor(red: 0.18, green: 0.11, blue: 0.07, alpha: 1)
            : CIColor(red: 0.96, green: 0.90, blue: 0.82, alpha: 1)

        let gradient = CIFilter.linearGradient()
        gradient.point0 = start
        gradient.point1 = end
        gradient.color0 = color0
        gradient.color1 = color1
        return (gradient.outputImage ?? CIImage(color: color0)).cropped(to: extent)
    }
}

private extension CIImage {
    func scaledAndCropped(to targetExtent: CGRect) -> CIImage {
        let sourceExtent = extent
        guard sourceExtent.width > 0, sourceExtent.height > 0 else {
            return cropped(to: targetExtent)
        }

        let scale = max(targetExtent.width / sourceExtent.width, targetExtent.height / sourceExtent.height)
        let scaledImage = transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let dx = targetExtent.midX - scaledImage.extent.midX
        let dy = targetExtent.midY - scaledImage.extent.midY

        return scaledImage
            .transformed(by: CGAffineTransform(translationX: dx, y: dy))
            .cropped(to: targetExtent)
    }
}

private struct PlaybackToggleButtonStyle: ButtonStyle {
    let isActive: Bool
    private let hoverSize: CGFloat = 38

    func makeBody(configuration: Configuration) -> some View {
        ButtonBody(configuration: configuration, isActive: isActive, hoverSize: hoverSize)
    }

    private struct ButtonBody: View {
        let configuration: Configuration
        let isActive: Bool
        let hoverSize: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reducesMotion
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(isActive ? Color.primary : Color.primary.opacity(0.38))
                .frame(width: hoverSize, height: hoverSize)
                .scaleEffect(configuration.isPressed && !reducesMotion ? 0.92 : 1)
                .opacity(configuration.isPressed ? 0.78 : 1)
                .contentShape(Circle())
                .background {
                    if configuration.isPressed {
                        Circle()
                            .fill(MintTheme.pressedFill)
                    } else if isHovered {
                        Circle()
                            .fill(MintTheme.hoverFill)
                    }
                }
                .animation(reducesMotion ? nil : .snappy(duration: 0.16), value: isHovered)
                .animation(reducesMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
                .animation(reducesMotion ? nil : .snappy(duration: 0.18), value: isActive)
                .onHover { isHovered = $0 }
        }
    }
}

struct LyricsPlaybackFollower<Content: View>: View {
    let lines: [LyricLine]
    let player: AudioPlayer
    @ViewBuilder let content: (Int?) -> Content

    @State private var activeLine: ActiveLine? = nil

    private struct ActiveLine: Equatable {
        let index: Int
        let id: LyricLine.ID
    }

    var body: some View {
        let activeIndex: Int? = activeLine.flatMap {
            lines.indices.contains($0.index) && lines[$0.index].id == $0.id ? $0.index : nil
        }
        content(activeIndex)
            .onChange(of: player.currentTime, initial: true) { _, time in
                updateActiveLine(at: time)
            }
            .onChange(of: lines, initial: true) {
                updateActiveLine(at: player.currentTime)
            }
    }

    private func updateActiveLine(at time: TimeInterval) {
        var lowerBound = 0
        var upperBound = lines.count
        while lowerBound < upperBound {
            let middle = lowerBound + (upperBound - lowerBound) / 2
            if lines[middle].time <= time {
                lowerBound = middle + 1
            } else {
                upperBound = middle
            }
        }

        let index = lowerBound - 1
        let nextLine: ActiveLine? = index >= 0 ? ActiveLine(index: index, id: lines[index].id) : nil
        if activeLine != nextLine {
            activeLine = nextLine
        }
    }
}

struct SyncedLyricsView: View {
    enum Style {
        case overlay
        case widget
    }

    let lines: [LyricLine]
    let activeLineIndex: Int?
    var style: Style = .overlay
    var onSeek: ((TimeInterval) -> Void)?

    @Environment(SettingsManager.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var scrollPosition = ScrollPosition(idType: LyricLine.ID.self)
    @State private var viewportHeight: CGFloat = 0

    private var lineSpacing: CGFloat { style == .widget ? 0 : 18 }
    private var lyricFocusAnchorY: CGFloat { style == .widget ? 0.3 : 0.18 }
    private let compactFocusSpacerHeight: CGFloat = 132

    private var highlightedLineID: LyricLine.ID? {
        guard let activeLineIndex, lines.indices.contains(activeLineIndex) else { return nil }
        return lines[activeLineIndex].id
    }

    private var activeLineLyricWindow: TimeInterval {
        guard let activeLineIndex, lines.indices.contains(activeLineIndex) else { return 0.32 }

        let activeLine = lines[activeLineIndex]
        let nextLineTime = lines.indices.contains(activeLineIndex + 1)
            ? lines[activeLineIndex + 1].time
            : activeLine.time + 1.6
        return max(nextLineTime - activeLine.time, 0)
    }

    private var scrollTransitionDuration: TimeInterval {
        min(logisticTransitionDuration(for: activeLineLyricWindow) * 0.519, max(0.17, activeLineLyricWindow * 0.338))
    }

    private var highlightTransitionDuration: TimeInterval {
        min(logisticTransitionDuration(for: activeLineLyricWindow) * 0.58, max(0.22, activeLineLyricWindow * 0.42))
    }

    private func logisticTransitionDuration(for lyricWindow: TimeInterval) -> TimeInterval {
        let minimumDuration: TimeInterval = 0.68
        let maximumDuration: TimeInterval = 1.92
        let midpoint: TimeInterval = 2.0
        let steepness: TimeInterval = 2.2
        let normalized = 1 / (1 + exp(-steepness * (lyricWindow - midpoint)))

        return minimumDuration + (maximumDuration - minimumDuration) * normalized
    }

    private func activeLineTransitionAnimation(duration: TimeInterval) -> Animation {
        if reducesMotion { return .linear(duration: 0) }
        return .timingCurve(0.45, 0.0, 0.20, 1.0, duration: duration)
    }

    private func distanceFromActiveLine(for index: Int, activeLineIndex: Int?) -> Int {
        guard let activeLineIndex else { return 4 }
        return min(abs(index - activeLineIndex), 12)
    }

    var body: some View {
        let focusSpacerHeight = focusSpacerHeight(for: viewportHeight)
        let trailingSpacerHeight = style == .widget
            ? viewportHeight * (1 - lyricFocusAnchorY)
            : focusSpacerHeight
        let transitionAnimation = activeLineTransitionAnimation(duration: highlightTransitionDuration)

        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: lineSpacing) {
                Color.clear
                    .frame(height: focusSpacerHeight)

                ForEach(lines.enumerated(), id: \.element.id) { index, line in
                    lyricRow(
                        line: line,
                        distanceFromActiveLine: distanceFromActiveLine(for: index, activeLineIndex: activeLineIndex),
                        transitionAnimation: transitionAnimation
                    )
                    .id(line.id)
                }

                Color.clear
                    .frame(height: trailingSpacerHeight)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollPosition($scrollPosition, anchor: UnitPoint(x: 0.5, y: lyricFocusAnchorY))
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            if newHeight > 0 {
                viewportHeight = newHeight
                scrollToHighlightedLine(animated: false)
            }
        }
        .onAppear {
            scrollToHighlightedLine(animated: false)
        }
        .onChange(of: highlightedLineID) { _, _ in
            scrollToHighlightedLine(animated: true)
        }
        .onChange(of: lines) { _, _ in
            scrollToHighlightedLine(animated: false)
        }
    }

    @ViewBuilder
    private func lyricRow(line: LyricLine, distanceFromActiveLine: Int, transitionAnimation: Animation) -> some View {
        let row = LyricLineRow(
            line: line,
            distanceFromActiveLine: distanceFromActiveLine,
            isBlurEnabled: settings.lyricsBlurEnabled,
            transitionAnimation: transitionAnimation,
            style: style
        )
        if let onSeek {
            Button { onSeek(line.time) } label: { row }
                .buttonStyle(.plain)
                .accessibilityAddTraits(distanceFromActiveLine == 0 ? .isSelected : [])
        } else {
            row
        }
    }

    private func scrollToHighlightedLine(animated: Bool) {
        let targetLineID = highlightedLineID ?? (style == .widget ? lines.first?.id : nil)
        let performScroll = {
            if let targetLineID {
                scrollPosition.scrollTo(id: targetLineID, anchor: UnitPoint(x: 0.5, y: lyricFocusAnchorY))
            } else {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        if animated && !reducesMotion {
            withAnimation(.timingCurve(0.45, 0.0, 0.20, 1.0, duration: scrollTransitionDuration)) {
                performScroll()
            }
        } else {
            performScroll()
        }
    }

    private func focusSpacerHeight(for viewportHeight: CGFloat) -> CGFloat {
        if style == .widget { return viewportHeight * lyricFocusAnchorY }
        let centeredSpacerHeight = viewportHeight * lyricFocusAnchorY
        let compactHeightLimit = min(compactFocusSpacerHeight, viewportHeight * 0.28)
        let compactRatio = min(max((viewportHeight - 600) / 180, 0), 1)

        return compactHeightLimit + (centeredSpacerHeight - compactHeightLimit) * compactRatio
    }
}

private struct LyricLineRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let line: LyricLine
    let distanceFromActiveLine: Int
    let isBlurEnabled: Bool
    let transitionAnimation: Animation
    let style: SyncedLyricsView.Style

    var body: some View {
        let text = Text(line.text)
            .font(.system(size: style == .widget ? 12 : 24, weight: .semibold))
            .lineSpacing(style == .widget ? 2 : 8)
            .foregroundStyle(foregroundColor)
            .opacity(opacity)

        Group {
            if isBlurEnabled {
                text.blur(radius: blurRadius)
            } else {
                text
            }
        }
        .frame(minHeight: style == .widget ? 25 : nil, alignment: .leading)
        .contentShape(Rectangle())
        .animation(transitionAnimation, value: distanceFromActiveLine)
    }

    private var foregroundColor: Color {
        if style == .widget {
            let foreground: Color = colorScheme == .dark ? .white : .black
            return distanceFromActiveLine == 0 ? foreground : foreground.opacity(0.78)
        }
        return distanceFromActiveLine == 0 ? .primary : .secondary
    }

    private var blurRadius: CGFloat {
        guard isBlurEnabled else { return 0 }
        if style == .widget {
            guard (2...5).contains(distanceFromActiveLine) else { return 0 }
            return CGFloat(distanceFromActiveLine - 1) * 0.35
        }

        switch distanceFromActiveLine {
        case 0:
            return 0
        case 1:
            return 0.25
        case 2:
            return 0.48
        case 3:
            return 0.70
        case 4:
            return 0.92
        case 5:
            return 1.14
        case 6:
            return 1.36
        case 7:
            return 1.58
        case 8:
            return 1.80
        case 9:
            return 2.02
        case 10:
            return 2.24
        case 11:
            return 2.42
        default:
            return 2.6
        }
    }

    private var opacity: Double {
        if style == .widget { return 1 }
        switch distanceFromActiveLine {
        case 0:
            return 0.98
        case 1:
            return 0.62
        case 2:
            return 0.58
        case 3:
            return 0.54
        case 4:
            return 0.50
        case 5:
            return 0.46
        case 6:
            return 0.42
        case 7:
            return 0.38
        case 8:
            return 0.35
        case 9:
            return 0.32
        case 10:
            return 0.29
        case 11:
            return 0.27
        default:
            return 0.25
        }
    }
}

private struct PlainLyricsView: View {
    let lines: [String]
    @Environment(SettingsManager.self) private var settings

    var body: some View {
        if lines.isEmpty {
            LyricsInfoStateView(
                title: settings.text(.noLyrics),
                detail: settings.text(.emptyLyrics)
            )
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(lines.enumerated(), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 24, weight: .semibold))
                            .lineSpacing(8)
                            .foregroundStyle(.secondary)
                            .opacity(0.72)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 48)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct LyricsInfoStateView: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.primary)

            Text(detail)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

struct LyricsWindowView: View {
    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(SettingsManager.self) private var settings
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if let currentSong = audioPlayer.currentSong {
                LyricsOverlayView(song: currentSong) {
                    dismissWindow(id: "lyrics")
                }
            } else {
                EmptyLyricsWindowView {
                    dismissWindow(id: "lyrics")
                }
            }
        }
        .frame(minWidth: 980, minHeight: 600)
        .background {
            WindowFrameObserver(windowKind: .lyrics, enablesFullScreenPrimary: true)
                .frame(width: 0, height: 0)
            PlaybackSpaceKeyHandler()
                .frame(width: 0, height: 0)
        }
    }
}

struct WindowFrameObserver: NSViewRepresentable {
    let windowKind: WindowFramePersistence.Window
    var enablesFullScreenPrimary = false

    func makeNSView(context: Context) -> HostView {
        HostView(windowKind: windowKind, enablesFullScreenPrimary: enablesFullScreenPrimary)
    }

    func updateNSView(_ nsView: HostView, context: Context) {
        nsView.windowKind = windowKind
        nsView.enablesFullScreenPrimary = enablesFullScreenPrimary
    }

    static func dismantleNSView(_ nsView: HostView, coordinator: ()) {
        nsView.stopObservingWindow()
    }

    final class HostView: NSView {
        var windowKind: WindowFramePersistence.Window
        var enablesFullScreenPrimary: Bool
        private weak var configuredWindow: NSWindow?
        private var frameObservers: [NSObjectProtocol] = []

        init(windowKind: WindowFramePersistence.Window, enablesFullScreenPrimary: Bool) {
            self.windowKind = windowKind
            self.enablesFullScreenPrimary = enablesFullScreenPrimary
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        deinit {
            removeFrameObservers()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard configuredWindow !== window else { return }
            stopObservingWindow()
            guard let window else { return }

            configuredWindow = window
            if enablesFullScreenPrimary {
                window.collectionBehavior.insert(.fullScreenPrimary)
                window.collectionBehavior.remove(.fullScreenAuxiliary)
            }
            observeFrameChanges(for: window)
        }

        func stopObservingWindow() {
            removeFrameObservers()
            configuredWindow = nil
        }

        private func observeFrameChanges(for window: NSWindow) {
            let center = NotificationCenter.default
            let notifications: [NSNotification.Name] = [
                NSWindow.didMoveNotification,
                NSWindow.didResizeNotification,
                NSWindow.didEndLiveResizeNotification,
                NSWindow.willCloseNotification
            ]

            frameObservers = notifications.map { name in
                center.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                    guard let self, let window, self.configuredWindow === window else { return }
                    WindowFramePersistence.saveFrame(window.frame, for: self.windowKind)
                }
            }
        }

        private func removeFrameObservers() {
            frameObservers.forEach(NotificationCenter.default.removeObserver)
            frameObservers = []
        }
    }
}

enum WindowFramePersistence {
    enum Window: String {
        case lyrics
        case settings
    }

    static func savedFrame(for window: Window) -> CGRect? {
        guard let frameString = AppConfiguration.sharedUserDefaults.string(forKey: key(for: window)) else { return nil }

        let frame = NSRectFromString(frameString)
        return frame.isEmpty ? nil : frame
    }

    static func saveFrame(_ frame: CGRect, for window: Window) {
        AppConfiguration.sharedUserDefaults.set(NSStringFromRect(frame), forKey: key(for: window))
    }

    static func constrainedFrame(_ frame: CGRect, minimumSize: CGSize, displayFrame: CGRect) -> CGRect {
        var constrainedFrame = frame
        constrainedFrame.size.width = min(max(constrainedFrame.width, minimumSize.width), displayFrame.width)
        constrainedFrame.size.height = min(max(constrainedFrame.height, minimumSize.height), displayFrame.height)

        if !displayFrame.intersects(constrainedFrame) {
            constrainedFrame.origin.x = displayFrame.midX - constrainedFrame.width / 2
            constrainedFrame.origin.y = displayFrame.midY - constrainedFrame.height / 2
        }

        return constrainedFrame
    }

    private static func key(for window: Window) -> String {
        AppConfiguration.userDefaultsKey("window.\(window.rawValue).frame")
    }
}

private struct EmptyLyricsWindowView: View {
    @Environment(SettingsManager.self) private var settings
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.regularMaterial)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "music.note")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text(settings.text(.noSongPlaying))
                    .font(.title3.weight(.bold))

                Button(settings.text(.close), action: onClose)
                    .buttonStyle(.borderedProminent)
            }
        }
        .onAppear {
            DispatchQueue.main.async {
                onClose()
            }
        }
    }
}
