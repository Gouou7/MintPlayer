import SwiftUI
import AppKit

struct MainView: View {
    private enum EmbeddedLyricsPhase {
        case closed
        case presenting
        case presented
        case dismissing
    }

    let isLyricsWindowOpen: Bool

    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(SettingsManager.self) private var settings

    @SceneStorage("sidebar.isCollapsed") private var isSidebarCollapsed = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var selection: LibrarySelection = .home
    @State private var embeddedLyricsPhase: EmbeddedLyricsPhase = .closed
    @State private var lyricsArtworkTransition = LyricsArtworkTransition()
    @State private var isLyricsImmersiveFullScreen = false
    @State private var isFolderImporterPresented = false

    private let playerBarWidth: CGFloat = 648
    private var isLyricsMounted: Bool { embeddedLyricsPhase != .closed }

    var body: some View {
        ZStack {
            NativeLibrarySplitView(
                columnVisibility: $columnVisibility,
                minimumDetailWidth: playerBarWidth
            ) {
                SidebarView(selection: $selection)
                    .toolbar(removing: isLyricsMounted ? .sidebarToggle : nil)
            } detail: {
                ZStack(alignment: .bottom) {
                    contentView
                        .safeAreaInset(edge: .top, spacing: 0) { LibraryActivityView() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    PlayerBarView(artworkTransition: reducesMotion ? nil : lyricsArtworkTransition) {
                        showLyrics()
                    }
                    .frame(width: playerBarWidth)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 20)
                }
                .navigationTitle(currentTitle)
                .toolbar {
                    if !isLyricsMounted && isSidebarCollapsed {
                        ToolbarItem(placement: .principal) {
                            CollapsedSidebarNavigationPicker(selection: $selection)
                        }
                    }
                }
            }
            .scrollEdgeEffectStyle(.automatic, for: .top)
            .scrollEdgeEffectHidden(isLyricsMounted, for: .top)
            .disabled(isLyricsMounted)
            .accessibilityHidden(isLyricsMounted)

            if isLyricsMounted, let song = audioPlayer.currentSong {
                EmbeddedLyricsSlideHost(
                    isPresented: embeddedLyricsPhase != .dismissing,
                    reducesMotion: reducesMotion,
                    artworkTransition: lyricsArtworkTransition,
                    onPresented: finishPresentingEmbeddedLyrics,
                    onDismissed: finishDismissingEmbeddedLyrics
                ) {
                    embeddedLyricsContent(for: song)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(edges: .top)
            }
        }
        .environment(\.isPlayerOverlayPresented, isLyricsMounted)
        .toolbar(removing: isLyricsMounted ? .title : nil)
        .toolbarBackgroundVisibility(isLyricsMounted ? .hidden : .automatic, for: .windowToolbar)
        .toolbarVisibility(isLyricsMounted && isLyricsImmersiveFullScreen ? .hidden : .automatic, for: .windowToolbar)
        .toolbar {
            if isLyricsMounted {
                if !isLyricsImmersiveFullScreen {
                    ToolbarSpacer(.flexible)
                }

                ToolbarItem(id: "embeddedLyrics.close", placement: .automatic) {
                    if isLyricsImmersiveFullScreen {
                        // Keep a non-interactive placeholder so NSToolbar never becomes empty in full screen,
                        // which otherwise collapses NSToolbarFullScreenWindow and leaves it blank on dismiss.
                        Color.clear
                            .frame(width: 1, height: 28)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    } else {
                        Button(action: dismissEmbeddedLyrics) {
                            Label(settings.text(.close), systemImage: "chevron.down")
                        }
                        .labelStyle(.iconOnly)
                        .environment(\.colorScheme, .dark)
                        .help(settings.text(.close))
                        .accessibilityLabel(settings.text(.close))
                    }
                }
                .sharedBackgroundVisibility(isLyricsImmersiveFullScreen ? .hidden : .automatic)
            }
        }
        .focusedSceneValue(\.isFolderImporterPresented, $isFolderImporterPresented)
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
        .frame(minWidth: 980, minHeight: 600)
        .task(id: LyricsBackdropArtwork.cacheKey(for: audioPlayer.currentSong?.coverPath)) {
            LyricsBackdropPrewarmer.prewarm(coverPath: audioPlayer.currentSong?.coverPath)
        }
        .background {
            WindowFullScreenObserver(isFullScreen: $isLyricsImmersiveFullScreen)
                .frame(width: 0, height: 0)
            if isLyricsMounted && isLyricsImmersiveFullScreen {
                FullScreenToolbarMousePassthrough()
                    .frame(width: 0, height: 0)
            }
            PlaybackSpaceKeyHandler()
                .frame(width: 0, height: 0)
        }
        .onAppear {
            let desiredVisibility: NavigationSplitViewVisibility = isSidebarCollapsed ? .detailOnly : .all
            if columnVisibility != desiredVisibility {
                columnVisibility = desiredVisibility
            }
        }
        .onChange(of: columnVisibility) { _, newValue in
            let collapsed = newValue == .detailOnly
            if isSidebarCollapsed != collapsed {
                isSidebarCollapsed = collapsed
            }
        }
        .onChange(of: audioPlayer.currentSong?.id) { _, songID in
            lyricsArtworkTransition.finish()
            if songID == nil, isLyricsMounted {
                embeddedLyricsPhase = .closed
            }
        }
        .onChange(of: reducesMotion) {
            if reducesMotion { lyricsArtworkTransition.finish() }
        }
        .onExitCommand(perform: isLyricsMounted ? dismissEmbeddedLyrics : nil)
        .onChange(of: musicLibrary.favoriteSongs.isEmpty) { _, isEmpty in
            if isEmpty, selection == .favorites {
                selection = .home
            }
        }
    }

    private func embeddedLyricsContent(for song: Song) -> some View {
        LyricsOverlayView(
            song: song,
            extendsBackgroundIntoSafeArea: false,
            isImmersiveFullScreen: isLyricsImmersiveFullScreen,
            allowsBackgroundAnimation: embeddedLyricsPhase == .presented,
            artworkTransition: reducesMotion ? nil : lyricsArtworkTransition,
            onClose: dismissEmbeddedLyrics
        )
        .environment(audioPlayer)
        .environment(settings)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var currentTitle: String {
        switch selection {
        case .home:
            return settings.text(.home)
        case .songs:
            return settings.text(.songs)
        case .albums:
            return settings.text(.albums)
        case .artists:
            return settings.text(.artists)
        case .favorites:
            return settings.text(.favorites)
        case .playlist(let id):
            return musicLibrary.playlists.first(where: { $0.id == id })?.name ?? settings.text(.playlists)
        case .folder(let id):
            return musicLibrary.librarySources.first(where: { $0.id == id })?.name ?? settings.text(.folders)
        }
    }

    @ViewBuilder
    private var contentView: some View {
        switch selection {
        case .home:
            HomeView(
                onNavigate: { destination in selection = destination },
                onShowLyrics: showFullScreenLyrics
            )
            .dropToImport()
        case .songs:
            SongsView(title: settings.text(.songs), subtitle: settings.songCount(musicLibrary.songs.count))
                .dropToImport()
        case .albums:
            AlbumsView()
                .dropToImport()
        case .artists:
            ArtistsView()
                .dropToImport()
        case .favorites:
            SongsView(
                title: settings.text(.favorites),
                subtitle: settings.songCount(musicLibrary.favoriteSongs.count),
                scopedSongs: musicLibrary.favoriteSongs,
                columnPreferenceScope: .favorites
            )
            .dropToImport()
        case .playlist(let id):
            if let playlist = musicLibrary.playlists.first(where: { $0.id == id }) {
                SongsView(
                    title: playlist.name,
                    subtitle: settings.songCount(playlist.songs.count),
                    description: playlist.description,
                    scopedSongs: playlist.songs,
                    playlistId: id,
                    columnPreferenceScope: .playlist
                )
                .dropToImport()
            } else {
                ContentUnavailableView(settings.text(.playlistNotFound), systemImage: "list.bullet")
            }
        case .folder(let id):
            if let source = musicLibrary.librarySources.first(where: { $0.id == id }) {
                let sourceSongs = musicLibrary.songs(in: source)
                SongsView(
                    title: source.name,
                    subtitle: "\(settings.songCount(sourceSongs.count)) · \(source.path)",
                    scopedSongs: sourceSongs,
                    presentation: .table,
                    columnPreferenceScope: .folder
                )
                .dropToImport()
            } else {
                ContentUnavailableView(settings.text(.folderNotFound), systemImage: "folder")
            }
        }
    }

    private func showFullScreenLyrics() {
        guard audioPlayer.currentSong != nil else { return }
        presentEmbeddedLyrics()
    }

    private func showLyrics() {
        guard audioPlayer.currentSong != nil else { return }

        switch settings.lyricsPresentationMode {
        case .embedded where !isLyricsWindowOpen:
            presentEmbeddedLyrics()
        case .embedded, .separateWindow:
            openWindow(id: "lyrics")
        }
    }

    private func presentEmbeddedLyrics() {
        guard embeddedLyricsPhase == .closed, audioPlayer.currentSong != nil else { return }
        embeddedLyricsPhase = .presenting
    }

    private func finishPresentingEmbeddedLyrics() {
        guard embeddedLyricsPhase == .presenting else { return }
        embeddedLyricsPhase = .presented
    }

    private func dismissEmbeddedLyrics() {
        guard embeddedLyricsPhase == .presenting || embeddedLyricsPhase == .presented else { return }
        embeddedLyricsPhase = .dismissing
    }

    private func finishDismissingEmbeddedLyrics() {
        guard embeddedLyricsPhase == .dismissing else { return }
        embeddedLyricsPhase = .closed
    }
}

/// Hosts the embedded lyrics page in a dedicated Core Animation layer so slide/fade
/// transitions rasterize once on the GPU instead of redrawing SwiftUI blur trees per frame.
private struct EmbeddedLyricsSlideHost<Content: View>: NSViewRepresentable {
    let isPresented: Bool
    let reducesMotion: Bool
    let artworkTransition: LyricsArtworkTransition
    let onPresented: () -> Void
    let onDismissed: () -> Void
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> Viewport {
        Viewport(artworkTransition: artworkTransition)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Viewport, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width: width, height: height)
    }

    func updateNSView(_ viewport: Viewport, context: Context) {
        viewport.update(
            rootView: content(),
            isPresented: isPresented,
            reducesMotion: reducesMotion,
            onPresented: onPresented,
            onDismissed: onDismissed
        )
    }

    static func dismantleNSView(_ viewport: Viewport, coordinator: ()) {
        viewport.teardown()
    }

    final class Viewport: NSView {
        private let artworkTransition: LyricsArtworkTransition
        private var hostingView: NSHostingView<Content>?
        private var wantsPresentation = false
        private var targetIsPresented = false
        private var isAnimating = false
        private var hasScheduledInitialPresentation = false
        private var reducesMotion = false
        private var transitionID = 0
        private var onPresented: (() -> Void)?
        private var onDismissed: (() -> Void)?

        init(artworkTransition: LyricsArtworkTransition) {
            self.artworkTransition = artworkTransition
            super.init(frame: .zero)
            wantsLayer = true
            clipsToBounds = true
            layerContentsRedrawPolicy = .never
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        func update(
            rootView: Content,
            isPresented: Bool,
            reducesMotion: Bool,
            onPresented: @escaping () -> Void,
            onDismissed: @escaping () -> Void
        ) {
            let presentationChanged = wantsPresentation != isPresented
            let motionChanged = self.reducesMotion != reducesMotion
            wantsPresentation = isPresented
            self.reducesMotion = reducesMotion
            self.onPresented = isPresented ? onPresented : nil
            self.onDismissed = isPresented ? nil : onDismissed

            if let hostingView {
                hostingView.rootView = rootView
            } else {
                let host = NSHostingView(rootView: rootView)
                host.sizingOptions = []
                host.safeAreaRegions = []
                host.appearance = NSAppearance(named: .darkAqua)
                host.wantsLayer = true
                host.layer?.drawsAsynchronously = false
                host.frame = CGRect(origin: hostOrigin(isPresented: false), size: bounds.size)
                host.alphaValue = reducesMotion ? 0 : 1
                host.autoresizingMask = [.width, .height]
                host.setAccessibilityHidden(true)
                addSubview(host)
                hostingView = host
            }

            if presentationChanged || motionChanged {
                needsLayout = true
            }
            if !isPresented && !targetIsPresented && !isAnimating {
                transitionID += 1
                hasScheduledInitialPresentation = false
                if let callback = self.onDismissed {
                    self.onDismissed = nil
                    DispatchQueue.main.async {
                        callback()
                    }
                }
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            needsLayout = true
        }

        override func layout() {
            super.layout()
            guard let host = hostingView else { return }

            if host.frame.size != bounds.size {
                host.setFrameSize(bounds.size)
            }

            if !isAnimating {
                placeHost(isPresented: targetIsPresented)
            }

            guard window != nil, !bounds.isEmpty else { return }
            let needsTransition = wantsPresentation != targetIsPresented
            guard needsTransition else { return }

            if !isAnimating && !hasScheduledInitialPresentation && wantsPresentation && !targetIsPresented {
                hasScheduledInitialPresentation = true
                host.layoutSubtreeIfNeeded()
                let expectedID = transitionID
                // Defer to the next main run-loop turn so toolbar chrome updates don't compete with frame 1.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.transitionID == expectedID, self.wantsPresentation, !self.targetIsPresented else { return }
                    self.animate(toPresented: true)
                }
            } else if !wantsPresentation && targetIsPresented {
                animate(toPresented: false)
            } else if hasScheduledInitialPresentation && wantsPresentation != targetIsPresented {
                animate(toPresented: wantsPresentation)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard wantsPresentation, targetIsPresented, !isAnimating else { return nil }
            return super.hitTest(point)
        }

        func teardown() {
            transitionID += 1
            isAnimating = false
            hasScheduledInitialPresentation = false
            targetIsPresented = false
            wantsPresentation = false
            onPresented = nil
            onDismissed = nil
            artworkTransition.finish()
            hostingView?.layer?.shouldRasterize = false
            hostingView?.removeFromSuperview()
            hostingView = nil
        }

        private func hostOrigin(isPresented: Bool) -> CGPoint {
            CGPoint(x: bounds.minX, y: isPresented || reducesMotion ? bounds.minY : bounds.minY - bounds.height)
        }

        private func placeHost(isPresented: Bool) {
            guard let host = hostingView else { return }
            let origin = hostOrigin(isPresented: isPresented)
            if host.frame.origin != origin {
                host.setFrameOrigin(origin)
            }
            let alpha: CGFloat = isPresented || !reducesMotion ? 1 : 0
            if host.alphaValue != alpha {
                host.alphaValue = alpha
            }
        }

        private func animate(toPresented isPresented: Bool) {
            guard let host = hostingView else { return }
            transitionID += 1
            let id = transitionID
            targetIsPresented = isPresented
            isAnimating = true
            host.setAccessibilityHidden(true)

            let duration: TimeInterval = reducesMotion ? 0.18 : 0.46
            let timing = CAMediaTimingFunction(controlPoints: 0.28, 0.86, 0.32, 1.0)
            if !reducesMotion {
                host.layoutSubtreeIfNeeded()
                artworkTransition.animate(
                    in: self,
                    presenting: isPresented,
                    destinationOffset: hostOrigin(isPresented: true).y - host.frame.minY,
                    duration: duration,
                    timing: timing
                )
            }

            if let layer = host.layer {
                layer.shouldRasterize = true
                layer.rasterizationScale = window?.backingScaleFactor ?? 2
            }

            let targetOrigin = hostOrigin(isPresented: isPresented)
            let targetAlpha: CGFloat = isPresented || !reducesMotion ? 1 : 0

            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.allowsImplicitAnimation = true
                context.timingFunction = timing
                if host.frame.origin != targetOrigin {
                    host.animator().setFrameOrigin(targetOrigin)
                }
                if host.alphaValue != targetAlpha {
                    host.animator().alphaValue = targetAlpha
                }
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.transitionID == id else { return }
                    self.isAnimating = false
                    self.artworkTransition.finish()
                    self.hostingView?.layer?.shouldRasterize = false
                    self.placeHost(isPresented: isPresented)
                    self.hostingView?.setAccessibilityHidden(!isPresented || !self.wantsPresentation)
                    if isPresented, self.wantsPresentation {
                        self.onPresented?()
                    } else if !isPresented && !self.wantsPresentation, let onDismissed = self.onDismissed {
                        self.onDismissed = nil
                        onDismissed()
                    }
                }
            }
        }
    }
}

private struct FullScreenToolbarMousePassthrough: NSViewRepresentable {
    func makeNSView(context: Context) -> Monitor { Monitor() }

    func updateNSView(_ nsView: Monitor, context: Context) {}

    static func dismantleNSView(_ nsView: Monitor, coordinator: ()) {
        nsView.stopObserving()
    }

    final class Monitor: NSView {
        private weak var toolbarWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard let window else { return }

            let center = NotificationCenter.default
            for name in [NSWindow.didUpdateNotification, NSWindow.didEnterFullScreenNotification] {
                center.addObserver(self, selector: #selector(windowDidUpdate(_:)), name: name, object: window)
            }
            for name in [NSWindow.willExitFullScreenNotification, NSWindow.willCloseNotification] {
                center.addObserver(self, selector: #selector(windowWillCloseOrExitFullScreen(_:)), name: name, object: window)
            }
            updateToolbarMouseHandling()
        }

        func stopObserving() {
            NotificationCenter.default.removeObserver(self)
            restoreToolbarMouseHandling()
        }

        @objc private func windowDidUpdate(_ notification: Notification) {
            updateToolbarMouseHandling()
        }

        @objc private func windowWillCloseOrExitFullScreen(_ notification: Notification) {
            stopObserving()
        }

        private func updateToolbarMouseHandling() {
            guard let window, window.styleMask.contains(.fullScreen) else { return }
            if let toolbarWindow, toolbarWindow.isVisible {
                if !toolbarWindow.ignoresMouseEvents { toolbarWindow.ignoresMouseEvents = true }
                return
            }
            restoreToolbarMouseHandling()

            let frame = window.frame
            let contentTop = window.convertToScreen(window.contentLayoutRect).maxY
            guard contentTop < frame.maxY else { return }
            let point = NSPoint(x: frame.midX + frame.width / 4, y: (contentTop + frame.maxY) / 2)
            let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)

            // Verify the detached toolbar is directly above this window before changing its hit testing.
            guard let toolbar = NSApp.window(withWindowNumber: number),
                  NSStringFromClass(type(of: toolbar)) == "NSToolbarFullScreenWindow",
                  NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: number) == window.windowNumber else { return }

            toolbarWindow = toolbar
            toolbar.ignoresMouseEvents = true
        }

        private func restoreToolbarMouseHandling() {
            toolbarWindow?.ignoresMouseEvents = false
            toolbarWindow = nil
        }
    }
}

struct WindowFullScreenObserver: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isFullScreen: $isFullScreen)
    }

    func makeNSView(context: Context) -> HostView {
        let view = HostView()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: HostView, context: Context) {
        context.coordinator.isFullScreen = $isFullScreen
    }

    static func dismantleNSView(_ nsView: HostView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    final class HostView: NSView {
        weak var coordinator: Coordinator?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            coordinator?.observe(window: window)
        }
    }

    final class Coordinator {
        var isFullScreen: Binding<Bool>
        private weak var observedWindow: NSWindow?
        private var observers: [NSObjectProtocol] = []

        init(isFullScreen: Binding<Bool>) {
            self.isFullScreen = isFullScreen
        }

        deinit {
            stopObserving()
        }

        func observe(window: NSWindow?) {
            guard observedWindow !== window else { return }
            stopObserving()
            guard let window else {
                publish(false)
                return
            }

            observedWindow = window
            publish(window.styleMask.contains(.fullScreen))

            let center = NotificationCenter.default
            let events: [(NSNotification.Name, Bool)] = [
                (NSWindow.willEnterFullScreenNotification, true),
                (NSWindow.didEnterFullScreenNotification, true),
                (NSWindow.willExitFullScreenNotification, false),
                (NSWindow.didExitFullScreenNotification, false)
            ]
            observers = events.map { name, flag in
                center.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                    guard let self, let window, self.observedWindow === window else { return }
                    self.publish(flag)
                }
            }
        }

        func stopObserving() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            observedWindow = nil
        }

        private func publish(_ value: Bool) {
            Task { @MainActor [weak self] in
                guard let self, self.isFullScreen.wrappedValue != value else { return }
                self.isFullScreen.wrappedValue = value
            }
        }
    }
}

private struct CollapsedSidebarNavigationPicker: View {
    @Binding var selection: LibrarySelection
    @Environment(SettingsManager.self) private var settings

    private let items: [LibrarySidebarItem] = [.home, .songs, .albums, .artists]

    var body: some View {
        Picker(settings.text(.library), selection: selectedItem) {
            ForEach(items, id: \.self) { item in
                Text(item.title(language: settings.effectiveLanguage))
                    .tag(Optional(item))
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private var selectedItem: Binding<LibrarySidebarItem?> {
        Binding(
            get: { LibrarySidebarItem(selection: selection) },
            set: { item in
                guard let item else { return }
                selection = item.selection
            }
        )
    }
}

private extension LibrarySidebarItem {
    init?(selection: LibrarySelection) {
        switch selection {
        case .home:
            self = .home
        case .songs:
            self = .songs
        case .albums:
            self = .albums
        case .artists:
            self = .artists
        case .favorites, .playlist, .folder:
            return nil
        }
    }
}
