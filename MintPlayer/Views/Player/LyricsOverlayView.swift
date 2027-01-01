import SwiftUI
import AppKit
import QuartzCore
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers
import Combine

struct LyricsOverlayView: View {
    let song: Song
    var extendsBackgroundIntoSafeArea = true
    var isImmersiveFullScreen = false
    var allowsBackgroundAnimation = true
    var artworkTransition: LyricsArtworkTransition?
    let onClose: () -> Void

    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(SettingsManager.self) private var settings
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.appearsActive) private var appearsActive

    @State private var lyricsState: LyricsLoadState = .loading
    @State private var loadedLyricsSource: String?
    @State private var lyricsReloadGeneration = 0
    @State private var previousButtonWiggleID = 0
    @State private var nextButtonWiggleID = 0
    @State private var isLyricsFileImporterPresented = false
    @State private var controlsAreHidden = false
    @State private var isHoveringPlaybackControls = false
    @State private var isHoveringClose = false
    @State private var pointerIsInside = false
    @State private var trackingMenus: Set<ObjectIdentifier> = []
    @State private var hideControlsTask: Task<Void, Never>?
    @FocusState private var playbackControlsFocused: Bool
    @FocusState private var closeFocused: Bool

    private var canHideControls: Bool {
        isImmersiveFullScreen && allowsBackgroundAnimation && !voiceOverEnabled
            && !isHoveringPlaybackControls && !isHoveringClose
            && !playbackControlsFocused && !closeFocused
            && trackingMenus.isEmpty && !isLyricsFileImporterPresented
    }

    var body: some View {
        GeometryReader { geometry in
            mainContent(layout: LyricsOverlayLayout(size: geometry.size, isFullScreen: isImmersiveFullScreen))
        }
        .background {
            lyricsBackground
                .overlay { LyricsBackgroundEdgeFade() }
                .ignoresSafeArea(edges: extendsBackgroundIntoSafeArea ? .all : [])
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .overlay(alignment: .topTrailing) {
            if isImmersiveFullScreen {
                immersiveCloseButton
                    .focused($closeFocused)
                    .onHover { isHoveringClose = $0 }
                    .modifier(ImmersiveControlsVisibility(isHidden: controlsAreHidden))
                    .padding(.top, 20)
                    .padding(.trailing, 24)
            }
        }
        .onContinuousHover { phase in
            guard isImmersiveFullScreen else { return }
            switch phase {
            case .active:
                if !pointerIsInside { pointerIsInside = true }
                restartControlsIdleDelay()
            case .ended:
                pointerIsInside = false
            }
        }
        .onChange(of: canHideControls, initial: true) { restartControlsIdleDelay() }
        .onChange(of: isImmersiveFullScreen) {
            if !isImmersiveFullScreen {
                isHoveringClose = false
                pointerIsInside = false
                trackingMenus.removeAll()
            }
        }
        .onChange(of: controlsAreHidden) {
            if controlsAreHidden, pointerIsInside, appearsActive {
                NSCursor.setHiddenUntilMouseMoves(true)
            } else if !controlsAreHidden, appearsActive {
                NSCursor.setHiddenUntilMouseMoves(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { notification in
            if isImmersiveFullScreen, let menu = notification.object as? NSMenu {
                trackingMenus.insert(ObjectIdentifier(menu))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { notification in
            if let menu = notification.object as? NSMenu {
                trackingMenus.remove(ObjectIdentifier(menu))
            }
        }
        .onDisappear {
            hideControlsTask?.cancel()
            if controlsAreHidden, appearsActive { NSCursor.setHiddenUntilMouseMoves(false) }
        }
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

    @ViewBuilder
    private var lyricsBackground: some View {
        switch settings.lyricsBackgroundStyle {
        case .artwork:
            StaticLyricsBackground(coverPath: song.coverPath)
        case .animated:
            AnimatedLyricsBackground(
                coverPath: song.coverPath,
                isPlaying: audioPlayer.isPlaying,
                allowsAnimation: allowsBackgroundAnimation
            )
        }
    }

    private var immersiveCloseButton: some View {
        Button(action: onClose) {
            Image(systemName: "chevron.down")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help(settings.text(.close))
        .accessibilityLabel(settings.text(.close))
    }

    private func restartControlsIdleDelay() {
        hideControlsTask?.cancel()
        hideControlsTask = nil
        if controlsAreHidden { controlsAreHidden = false }
        guard canHideControls else { return }
        hideControlsTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            controlsAreHidden = true
            hideControlsTask = nil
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

            lyricsContent(fontSize: layout.lyricsFontSize)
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
            coverArtwork(size: artworkSize)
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

            VStack(alignment: .leading, spacing: verticalSpacing) {
                PlaybackProgressView(player: audioPlayer, songID: song.id, style: .lyrics)
                    .id(song.id)
                    .fixedSize(horizontal: false, vertical: true)

                playbackControls
                    .fixedSize(horizontal: false, vertical: true)

                lyricsOptions
            }
            .focused($playbackControlsFocused)
            .onHover { isHoveringPlaybackControls = $0 }
            .modifier(ImmersiveControlsVisibility(isHidden: controlsAreHidden))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func coverArtwork(size: CGFloat) -> some View {
        let artwork = ArtworkImage(
            path: song.coverPath,
            cornerRadius: 24,
            targetSize: CGSize(width: size, height: size),
            crossfadeChanges: true
        )
        if let artworkTransition {
            LyricsArtworkSurface(transition: artworkTransition, artwork: artwork)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            artwork
        }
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

            Spacer(minLength: 12)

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

            Spacer(minLength: 12)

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

            Spacer(minLength: 12)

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

            Spacer(minLength: 12)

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
    private func lyricsContent(fontSize: CGFloat) -> some View {
        switch loadedLyricsSource == lyricsSource ? lyricsState : .loading {
        case .loading:
            ProgressView(settings.text(.lyricsLoading))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .synced(let lines):
            LyricsPlaybackFollower(lines: lines, player: audioPlayer) { activeLineIndex in
                SyncedLyricsView(lines: lines, activeLineIndex: activeLineIndex, fontSize: fontSize) { time in
                    guard audioPlayer.currentSong?.id == song.id else { return }
                    audioPlayer.seek(to: time)
                }
            }
        case .plainText(let lines):
            PlainLyricsView(lines: lines, fontSize: fontSize)
        case .missing:
            LyricsInfoStateView(
                title: settings.text(.noLyrics),
                titleFont: .system(size: fontSize, weight: .semibold)
            )
        case .failed(let message):
            LyricsInfoStateView(
                title: settings.text(.lyricsUnavailable),
                detail: message
            )
        }
    }
}

private struct ImmersiveControlsVisibility: ViewModifier {
    let isHidden: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        content
            .opacity(isHidden ? 0 : 1)
            .allowsHitTesting(!isHidden)
            .accessibilityHidden(isHidden)
            .animation(reducesMotion ? nil : .easeInOut(duration: 0.22), value: isHidden)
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
    let lyricsFontSize: CGFloat

    private static let minimumArtworkSize: CGFloat = 160
    private static let minimumLyricsWidth: CGFloat = 340

    init(size: CGSize, isFullScreen: Bool) {
        let artworkLimit = isFullScreen ? min(max(size.height * 0.42, 160), 560) : 400
        let lyricsLimit = isFullScreen ? min(max(size.width * 0.45, 340), 1100) : 780
        lyricsFontSize = isFullScreen ? min(max(size.height * 0.034, 24), 42) : 24
        horizontalInset = max(44, min(74, size.width * 0.055))
        columnSpacing = min(max(34, size.width * 0.04), 78)
        leftPanelSpacing = max(10, min(22, size.height * 0.025))

        contentHeight = max(0, size.height)
        let availableWidth = max(0, size.width - horizontalInset * 2 - columnSpacing)
        let leftWidthBudget = max(Self.minimumArtworkSize, availableWidth - Self.minimumLyricsWidth)
        let proportionalLeftWidth = max(Self.minimumArtworkSize, availableWidth * 0.39)
        leftPanelWidth = min(max(artworkLimit, 340), leftWidthBudget, proportionalLeftWidth)
        lyricsWidth = min(lyricsLimit, max(Self.minimumLyricsWidth, availableWidth - leftPanelWidth))

        leftPanelAlignment = .center
        leftPanelOffsetY = min(max(8, size.height * 0.014), 12)
        maximumArtworkSize = min(artworkLimit, leftPanelWidth, max(Self.minimumArtworkSize, size.height - 235 - leftPanelSpacing * 4))
    }
}

private struct StaticLyricsBackground: View {
    let coverPath: String?
    @State private var image: NSImage?
    @State private var displayedCacheKey: String?
    @State private var previousImage: NSImage?
    @State private var showsPreviousImage = false

    private let imageTransitionDuration: TimeInterval = 0.36

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Rectangle()
                    .fill(Color(white: 0.08))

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
            Color.black.opacity(1 - (1 - 0.10) * (1 - 0.28))
        }
        .task(id: cacheKey) {
            await loadImage(for: cacheKey)
        }
    }

    private var currentDisplayedImage: NSImage? {
        image ?? LyricsBackdropCache.shared.cachedImage(for: coverPath)
    }

    private var cacheKey: String {
        LyricsBackdropArtwork.cacheKey(for: coverPath)
    }

    @MainActor
    private func loadImage(for requestedCacheKey: String) async {
        guard !Task.isCancelled, displayedCacheKey != requestedCacheKey else { return }

        if let cached = LyricsBackdropCache.shared.cachedImage(for: coverPath) {
            updateDisplayedImage(cached, cacheKey: requestedCacheKey)
            return
        }

        let loadedImage = await LyricsBackdropCache.shared.image(for: coverPath)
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
            if displayedCacheKey == nextCacheKey { previousImage = nil }
        }
    }
}

private struct LyricsBackgroundEdgeFade: View {
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [.black.opacity(0.18), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 74)

            Spacer(minLength: 0)

            LinearGradient(
                colors: [.clear, .black.opacity(0.16)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 74)
        }
        .allowsHitTesting(false)
    }
}

enum LyricsBackdropPrewarmer {
    @MainActor
    static func prewarm(coverPath: String?) {
        LyricsBackdropCache.shared.prewarm(coverPath: coverPath)
        LyricsPaletteCache.shared.prewarm(coverPath: coverPath)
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
    func cachedImage(for coverPath: String?) -> NSImage? {
        let key = LyricsBackdropArtwork.cacheKey(for: coverPath)
        return cache.object(forKey: key as NSString)
    }

    @MainActor
    func prewarm(coverPath: String?) {
        let key = LyricsBackdropArtwork.cacheKey(for: coverPath)
        guard cache.object(forKey: key as NSString) == nil, inFlight[key] == nil else { return }
        Task { @MainActor in
            _ = await image(for: coverPath)
        }
    }

    @MainActor
    func image(for coverPath: String?) async -> NSImage {
        let key = LyricsBackdropArtwork.cacheKey(for: coverPath)
        if let cachedImage = cache.object(forKey: key as NSString) {
            return cachedImage
        }
        if let task = inFlight[key] { return await task.value }
        let task = Task<NSImage, Never> {
            await ArtworkStore.shared.performImageWork {
                self.renderBackdrop(path: coverPath)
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

    private func renderBackdrop(path: String?) -> NSImage {
        let rect = CGRect(origin: .zero, size: pixelSize)
        guard let thumbnail = LyricsBackdropArtwork.thumbnail(for: path, maximumPixelSize: Int(rect.width)) else {
            return image(from: fallbackImage(extent: rect), extent: rect)
        }
        let blurredImage = CIImage(cgImage: thumbnail).scaledAndCropped(to: rect)
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 22])
            .cropped(to: rect)
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.22,
                kCIInputContrastKey: 1.08,
                kCIInputBrightnessKey: -0.06
            ])

        let overlayColor = CIColor(red: 0.05, green: 0.045, blue: 0.04, alpha: 0.42)
        let overlay = CIImage(color: overlayColor).cropped(to: rect)
        return image(from: overlay.composited(over: blurredImage), extent: rect)
    }

    private func image(from image: CIImage, extent: CGRect) -> NSImage {
        guard let cgImage = context.createCGImage(image, from: extent) else { return NSImage(size: pointSize) }
        return NSImage(cgImage: cgImage, size: pointSize)
    }

    private func fallbackImage(extent: CGRect) -> CIImage {
        let gradient = CIFilter.linearGradient()
        gradient.point0 = CGPoint(x: extent.minX, y: extent.maxY)
        gradient.point1 = CGPoint(x: extent.maxX, y: extent.minY)
        gradient.color0 = CIColor(red: 0.10, green: 0.10, blue: 0.10, alpha: 1)
        gradient.color1 = CIColor(red: 0.19, green: 0.19, blue: 0.19, alpha: 1)
        return (gradient.outputImage ?? CIImage(color: gradient.color0)).cropped(to: extent)
    }
}

enum LyricsBackdropArtwork {
    @MainActor
    static func cacheKey(for path: String?) -> String {
        "\(path ?? "empty")|\(ArtworkStore.shared.contentRevision)"
    }

    static func thumbnail(for path: String?, maximumPixelSize: Int) -> CGImage? {
        guard let path, !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path)
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize
        ] as CFDictionary

        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions)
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

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var activeLine: LyricLine?

    private struct FollowKey: Equatable {
        let lines: [LyricLine]
        let revision: Int
        let isPlaying: Bool
        let leadTime: TimeInterval
    }

    var body: some View {
        let key = FollowKey(
            lines: lines,
            revision: player.timelineRevision,
            isPlaying: player.isPlaying,
            leadTime: reducesMotion ? 0 : 0.12
        )
        let activeIndex: Int? = activeLine.flatMap { line in
            lines.indices.contains(line.id) && lines[line.id] == line ? line.id : nil
        }

        content(activeIndex)
            .task(id: key) {
                await followPlayback(key)
            }
    }

    private func followPlayback(_ key: FollowKey) async {
        while !Task.isCancelled, player.timelineRevision == key.revision, player.isPlaying == key.isPlaying {
            let time = player.preciseCurrentTime
            let lead = key.isPlaying ? key.leadTime : 0
            let nextIndex = nextLineIndex(after: time + lead)
            let line = nextIndex > 0 ? key.lines[nextIndex - 1] : nil
            if activeLine != line { activeLine = line }

            guard key.isPlaying, key.lines.indices.contains(nextIndex) else { return }
            let nextTime = key.lines[nextIndex].time - lead
            guard nextTime <= player.duration else { return }
            do {
                try await Task.sleep(for: .seconds(max(nextTime - time, 0.016)))
            } catch {
                return
            }
        }
    }

    private func nextLineIndex(after time: TimeInterval) -> Int {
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
        return lowerBound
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
    var fontSize: CGFloat = 24
    var onSeek: ((TimeInterval) -> Void)?

    @Environment(SettingsManager.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var scrollPosition = ScrollPosition(idType: LyricLine.ID.self)
    @State private var viewportHeight: CGFloat = 0
    @State private var isBrowsing = false
    @State private var followResumeGeneration = 0
    @State private var followResumeTask: Task<Void, Never>?

    private var focusAnchorY: CGFloat { style == .widget ? 0.3 : 0.18 }
    private var focusAnchor: UnitPoint { UnitPoint(x: 0.5, y: focusAnchorY) }
    private var transitionAnimation: Animation? { reducesMotion ? nil : .spring(duration: 0.55, bounce: 0) }
    private var highlightedLineID: LyricLine.ID? {
        guard let activeLineIndex, lines.indices.contains(activeLineIndex) else { return nil }
        return lines[activeLineIndex].id
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .frame(height: viewportHeight * focusAnchorY)

                ForEach(lines) { line in
                    lyricRow(line, isActive: line.id == highlightedLineID)
                }

                Color.clear
                    .frame(height: viewportHeight * (1 - focusAnchorY))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollPosition($scrollPosition, anchor: focusAnchor)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            guard newHeight > 0 else { return }
            viewportHeight = newHeight
            if !isBrowsing { scrollToHighlightedLine(animated: false) }
        }
        .onAppear { scrollToHighlightedLine(animated: false) }
        .onChange(of: highlightedLineID) {
            if !isBrowsing { scrollToHighlightedLine(animated: true) }
        }
        .onChange(of: followResumeGeneration) {
            if !isBrowsing { scrollToHighlightedLine(animated: true) }
        }
        .onScrollPhaseChange { _, phase in
            guard style == .overlay else { return }
            switch phase {
            case .tracking, .interacting, .decelerating:
                followResumeTask?.cancel()
                isBrowsing = true
            case .idle where isBrowsing:
                scheduleFollowResume()
            default:
                break
            }
        }
        .onDisappear {
            followResumeTask?.cancel()
            followResumeTask = nil
            isBrowsing = false
        }
    }

    @ViewBuilder
    private func lyricRow(_ line: LyricLine, isActive: Bool) -> some View {
        if style == .overlay && line.isInterlude {
            if isActive {
                InterludeDots()
                    .frame(height: fontSize * 1.3)
                    .padding(.bottom, 18)
            } else {
                Color.clear.frame(height: 0)
            }
        } else {
            let row = LyricLineRow(
                line: line,
                isActive: isActive,
                isBlurEnabled: settings.lyricsBlurEnabled,
                animation: transitionAnimation,
                style: style,
                fontSize: style == .widget ? 12 : fontSize,
                focusY: viewportHeight * focusAnchorY,
                falloff: max(viewportHeight * (style == .widget ? 0.75 : 0.55), 1)
            )
            if let onSeek {
                Button {
                    followResumeTask?.cancel()
                    followResumeTask = nil
                    isBrowsing = false
                    onSeek(line.time)
                    scroll(to: line.id, animated: true)
                } label: {
                    row
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isActive ? .isSelected : [])
                .padding(.bottom, 18)
            } else {
                row
            }
        }
    }

    private func scheduleFollowResume() {
        followResumeTask?.cancel()
        followResumeTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            followResumeTask = nil
            isBrowsing = false
            followResumeGeneration &+= 1
        }
    }

    private func scrollToHighlightedLine(animated: Bool) {
        scroll(to: highlightedLineID, animated: animated)
    }

    private func scroll(to lineID: LyricLine.ID?, animated: Bool) {
        withAnimation(animated ? transitionAnimation : nil) {
            if let lineID {
                scrollPosition.scrollTo(id: lineID, anchor: focusAnchor)
            } else {
                scrollPosition.scrollTo(edge: .top)
            }
        }
    }
}

private struct LyricLineRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let line: LyricLine
    let isActive: Bool
    let isBlurEnabled: Bool
    let animation: Animation?
    let style: SyncedLyricsView.Style
    let fontSize: CGFloat
    let focusY: CGFloat
    let falloff: CGFloat

    var body: some View {
        let isWidget = style == .widget
        let label = VStack(alignment: .leading, spacing: 6) {
            Group {
                if isActive, !isWidget, !line.words.isEmpty {
                    TimedLyricText(line: line)
                        .id(line.words)
                } else {
                    Text(line.text)
                        .foregroundStyle(foregroundColor)
                }
            }
            .font(.system(size: fontSize, weight: .semibold))
            .lineSpacing(isWidget ? 2 : 8)

            if !isWidget, let translation = line.translation {
                Text(translation)
                    .font(.system(size: fontSize * 0.7, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: isWidget ? 25 : nil, alignment: .leading)
        .scaleEffect(isWidget || isActive ? 1 : 0.96, anchor: .leading)
        .animation(animation, value: isActive)

        Group {
            if isBlurEnabled {
                label.visualEffect { content, proxy in
                    let distance = min(abs(proxy.frame(in: .scrollView).midY - focusY) / falloff, 1)
                    return content
                        .opacity(isActive || isWidget ? 1 : 0.62 - 0.37 * distance)
                        .blur(radius: isActive ? 0 : (isWidget ? 1.4 : 2.6) * distance)
                }
            } else if !isWidget {
                label.visualEffect { content, proxy in
                    let distance = min(abs(proxy.frame(in: .scrollView).midY - focusY) / falloff, 1)
                    return content.opacity(isActive ? 1 : 0.62 - 0.37 * distance)
                }
            } else {
                label
            }
        }
        .contentShape(Rectangle())
    }

    private var foregroundColor: Color {
        if style == .widget {
            let foreground: Color = colorScheme == .dark ? .white : .black
            return isActive ? foreground : foreground.opacity(0.78)
        }
        return isActive ? .primary : .secondary
    }
}

private struct TimedLyricText: View {
    let line: LyricLine

    @Environment(AudioPlayer.self) private var player
    @State private var spokenWordCount = 0

    private struct FollowKey: Equatable {
        let line: LyricLine
        let revision: Int
        let isPlaying: Bool
    }

    var body: some View {
        let key = FollowKey(line: line, revision: player.timelineRevision, isPlaying: player.isPlaying)
        Text(highlightedText)
            .accessibilityLabel(line.text)
            .task(id: key) { await followWords(key) }
    }

    private var highlightedText: AttributedString {
        var output = AttributedString()
        for (index, word) in line.words.enumerated() {
            var piece = AttributedString(word.text)
            piece.foregroundColor = index == spokenWordCount - 1 ? Color.white
                : Color.white.opacity(index < spokenWordCount ? 0.78 : 0.4)
            output.append(piece)
        }
        return output
    }

    private func followWords(_ key: FollowKey) async {
        while !Task.isCancelled, player.timelineRevision == key.revision, player.isPlaying == key.isPlaying {
            let time = player.preciseCurrentTime
            let nextIndex = key.line.words.firstIndex { $0.time > time } ?? key.line.words.count
            if spokenWordCount != nextIndex { spokenWordCount = nextIndex }
            guard key.isPlaying, key.line.words.indices.contains(nextIndex) else { return }
            let nextTime = key.line.words[nextIndex].time
            guard nextTime <= player.duration else { return }
            do {
                try await Task.sleep(for: .seconds(max(nextTime - time, 0.008)))
            } catch {
                return
            }
        }
    }
}

private struct InterludeDots: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(SettingsManager.self) private var settings

    var body: some View {
        Group {
            if reducesMotion {
                dots
            } else {
                dots.phaseAnimator([false, true]) { content, expanded in
                    content
                        .opacity(expanded ? 0.95 : 0.45)
                        .scaleEffect(expanded ? 1 : 0.85, anchor: .leading)
                } animation: { _ in
                    .easeInOut(duration: 0.9)
                }
            }
        }
        .accessibilityLabel(settings.text(.lyricsInterlude))
    }

    private var dots: some View {
        HStack(spacing: 7) {
            ForEach(0..<3) { _ in
                Circle().fill(.primary).frame(width: 7, height: 7)
            }
        }
        .accessibilityElement(children: .ignore)
    }
}

private struct PlainLyricsView: View {
    let lines: [String]
    let fontSize: CGFloat
    @Environment(SettingsManager.self) private var settings

    var body: some View {
        if lines.isEmpty {
            LyricsInfoStateView(
                title: settings.text(.noLyrics),
                titleFont: .system(size: fontSize, weight: .semibold)
            )
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(lines.enumerated(), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: fontSize, weight: .semibold))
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
    var detail: String? = nil
    var titleFont: Font = .system(size: 34, weight: .bold)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(titleFont)
                .foregroundStyle(.primary)

            if let detail {
                Text(detail)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

struct LyricsWindowView: View {
    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var isFullScreen = false

    var body: some View {
        Group {
            if let currentSong = audioPlayer.currentSong {
                LyricsOverlayView(song: currentSong, isImmersiveFullScreen: isFullScreen) {
                    dismissWindow(id: "lyrics")
                }
            } else {
                EmptyLyricsWindowView {
                    dismissWindow(id: "lyrics")
                }
            }
        }
        .frame(minWidth: 980, minHeight: 600)
        .toolbarVisibility(isFullScreen && audioPlayer.currentSong != nil ? .hidden : .automatic, for: .windowToolbar)
        .background {
            WindowFullScreenObserver(isFullScreen: $isFullScreen)
                .frame(width: 0, height: 0)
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
