import SwiftUI
import AppKit

struct MainView: View {
    private enum EmbeddedLyricsPhase {
        case closed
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
    @State private var isLyricsSurfaceVisible = false
    @State private var isLyricsImmersiveFullScreen = false
    @State private var windowHeight: CGFloat = 760
    @State private var isFolderImporterPresented = false

    private let playerBarWidth: CGFloat = 648
    private var isLyricsMounted: Bool { embeddedLyricsPhase != .closed }

    var body: some View {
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

                PlayerBarView {
                    showLyrics()
                }
                .frame(width: playerBarWidth)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.bottom, 20)
            }
            .navigationTitle(isLyricsMounted ? "" : currentTitle)
            .toolbar {
                if !isLyricsMounted && isSidebarCollapsed {
                    ToolbarItem(placement: .principal) {
                        CollapsedSidebarNavigationPicker(selection: $selection)
                    }
                }
            }
        }
        .scrollEdgeEffectStyle(.automatic, for: .top)
        .scrollEdgeEffectHidden(false, for: .top)
        .disabled(isLyricsMounted)
        .accessibilityHidden(isLyricsMounted)
        .overlay {
            if isLyricsMounted, let song = audioPlayer.currentSong {
                embeddedLyricsOverlay(for: song)
            }
        }
        .environment(\.isPlayerOverlayPresented, isLyricsMounted)
        .toolbar(removing: isLyricsMounted ? .title : nil)
        .toolbarBackgroundVisibility(isLyricsMounted ? .hidden : .automatic, for: .windowToolbar)
        .toolbarVisibility(isLyricsMounted && isLyricsImmersiveFullScreen ? .hidden : .automatic, for: .windowToolbar)
        .toolbar {
            if isLyricsMounted && !isLyricsImmersiveFullScreen {
                ToolbarSpacer(.flexible)

                ToolbarItem(id: "embeddedLyrics.close", placement: .automatic) {
                    Button(action: dismissEmbeddedLyrics) {
                        Label(settings.text(.close), systemImage: "chevron.down")
                    }
                    .labelStyle(.iconOnly)
                    .environment(\.colorScheme, .dark)
                    .help(settings.text(.close))
                    .accessibilityLabel(settings.text(.close))
                }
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
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            if newHeight > 0 {
                windowHeight = newHeight
            }
        }
        .background {
            WindowFullScreenObserver(isFullScreen: $isLyricsImmersiveFullScreen)
                .frame(width: 0, height: 0)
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
            if songID == nil, isLyricsMounted {
                isLyricsSurfaceVisible = false
                embeddedLyricsPhase = .closed
            }
        }
        .onExitCommand(perform: isLyricsMounted ? dismissEmbeddedLyrics : nil)
        .onChange(of: musicLibrary.favoriteSongs.isEmpty) { _, isEmpty in
            if isEmpty, selection == .favorites {
                selection = .home
            }
        }
    }

    private func embeddedLyricsOverlay(for song: Song) -> some View {
        LyricsOverlayView(song: song, extendsBackgroundIntoSafeArea: false, onClose: dismissEmbeddedLyrics)
            .overlay(alignment: .topTrailing) {
                if isLyricsImmersiveFullScreen {
                    ImmersiveLyricsControls(onClose: dismissEmbeddedLyrics)
                        .padding(.top, 20)
                        .padding(.trailing, 24)
                }
            }
            .environment(\.colorScheme, .dark)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .compositingGroup()
            .offset(y: isLyricsSurfaceVisible || reducesMotion ? 0 : windowHeight)
            .opacity(reducesMotion ? (isLyricsSurfaceVisible ? 1 : 0) : 1)
            .allowsHitTesting(embeddedLyricsPhase == .presented)
            .accessibilityHidden(!isLyricsSurfaceVisible)
            .ignoresSafeArea(.container, edges: .top)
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
        isLyricsSurfaceVisible = false
        embeddedLyricsPhase = .presented
        Task { @MainActor in
            await Task.yield()
            guard embeddedLyricsPhase == .presented else { return }
            withAnimation(.easeInOut(duration: reducesMotion ? 0.16 : 0.38)) {
                isLyricsSurfaceVisible = true
            }
        }
    }

    private func dismissEmbeddedLyrics() {
        guard embeddedLyricsPhase == .presented else { return }
        embeddedLyricsPhase = .dismissing
        withAnimation(.easeInOut(duration: reducesMotion ? 0.16 : 0.38)) {
            isLyricsSurfaceVisible = false
        } completion: {
            guard embeddedLyricsPhase == .dismissing else { return }
            embeddedLyricsPhase = .closed
        }
    }
}

private struct ImmersiveLyricsControls: View {
    @Environment(SettingsManager.self) private var settings
    let onClose: () -> Void

    var body: some View {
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
}

private struct WindowFullScreenObserver: NSViewRepresentable {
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
