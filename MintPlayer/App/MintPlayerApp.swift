import SwiftUI
import AppKit
import Combine

@main
struct MintPlayerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var audioPlayer = AudioPlayer()
    @StateObject private var musicLibrary = MusicLibrary()
    @StateObject private var settings = SettingsManager()
    @State private var isLyricsWindowOpen = false

    var body: some Scene {
        WindowGroup {
            MainView(isLyricsWindowOpen: isLyricsWindowOpen)
                .environmentObject(audioPlayer)
                .environmentObject(musicLibrary)
                .environmentObject(settings)
                .preferredColorScheme(settings.preferredColorScheme)
                .onAppear {
                    appDelegate.configure(audioPlayer: audioPlayer, musicLibrary: musicLibrary, settings: settings)
                }
        }
        .windowStyle(.automatic)
        .commands {
            PlayerCommands(audioPlayer: audioPlayer, musicLibrary: musicLibrary, settings: settings)
        }

        Window(settings.text(.lyrics), id: "lyrics") {
            LyricsWindowView()
                .environmentObject(audioPlayer)
                .environmentObject(settings)
                .preferredColorScheme(.dark)
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .onAppear {
                    isLyricsWindowOpen = true
                    appDelegate.configure(audioPlayer: audioPlayer, musicLibrary: musicLibrary, settings: settings)
                }
                .onDisappear { isLyricsWindowOpen = false }
        }
        .defaultSize(width: 1180, height: 760)
        .defaultWindowPlacement { _, context in
            let fallbackSize = CGSize(width: 1180, height: 760)
            let displayFrame = context.defaultDisplay.visibleRect

            guard let savedFrame = WindowFramePersistence.savedFrame(for: .lyrics) else {
                return WindowPlacement(size: fallbackSize)
            }

            let frame = WindowFramePersistence.constrainedFrame(
                savedFrame,
                minimumSize: CGSize(width: 980, height: 600),
                displayFrame: displayFrame
            )
            return WindowPlacement(frame.origin, size: frame.size)
        }
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings {
            LibrarySettingsView()
                .environmentObject(audioPlayer)
                .environmentObject(musicLibrary)
                .environmentObject(settings)
                .environmentObject(appDelegate.mcpService)
                .preferredColorScheme(settings.preferredColorScheme)
                .onAppear {
                    appDelegate.configure(audioPlayer: audioPlayer, musicLibrary: musicLibrary, settings: settings)
                }
        }
        .defaultWindowPlacement { _, context in
            let fallbackSize = CGSize(width: 620, height: 640)
            let displayFrame = context.defaultDisplay.visibleRect

            guard let savedFrame = WindowFramePersistence.savedFrame(for: .settings) else {
                return WindowPlacement(size: fallbackSize)
            }

            let frame = WindowFramePersistence.constrainedFrame(
                savedFrame,
                minimumSize: fallbackSize,
                displayFrame: displayFrame
            )
            return WindowPlacement(frame.origin, size: frame.size)
        }
        .windowResizability(.contentMinSize)
    }
}

private struct PlayerCommands: Commands {
    @ObservedObject var audioPlayer: AudioPlayer
    @ObservedObject var musicLibrary: MusicLibrary
    @ObservedObject var settings: SettingsManager
    @FocusedValue(\.librarySearchAction) private var searchAction

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button(settings.text(.addMusicFolder), action: { MusicFolderImporter.present(for: musicLibrary) })
                .keyboardShortcut("o", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button(settings.text(.focusSearch)) { searchAction?() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(searchAction == nil)
        }
        CommandMenu(settings.text(.playbackMenu)) {
            Button(settings.text(.playPause), action: audioPlayer.togglePlayPause)
                .keyboardShortcut("p", modifiers: .command)
                .disabled(audioPlayer.currentSong == nil)
            Button(settings.text(.previous), action: audioPlayer.previous)
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(audioPlayer.queue.isEmpty)
            Button(settings.text(.next), action: audioPlayer.next)
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(audioPlayer.queue.isEmpty)
            Divider()
            Toggle(settings.text(.shuffle), isOn: Binding(
                get: { audioPlayer.isShuffleEnabled }, set: { _ in audioPlayer.toggleShuffle() }
            ))
            Toggle(settings.text(.repeatMode), isOn: Binding(
                get: { audioPlayer.isRepeatEnabled }, set: { _ in audioPlayer.toggleRepeat() }
            ))
            Divider()
            Button(settings.text(.clearQueue), action: audioPlayer.clearQueue)
                .disabled(audioPlayer.upcomingSongs.isEmpty)
            Button(settings.text(.undoClearQueue), action: audioPlayer.undoClearQueue)
                .disabled(!audioPlayer.canUndoClearQueue)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let mcpService = MCPServiceController()
    private weak var audioPlayer: AudioPlayer?
    private weak var musicLibrary: MusicLibrary?
    private var librarySubscription: AnyCancellable?
    private var mcpSettingsSubscription: AnyCancellable?
    private var languageSubscription: AnyCancellable?
    private let mainMenuLocalizer = MainMenuLocalizer()
    private var didRestorePlaybackSession = false

    func configure(audioPlayer: AudioPlayer, musicLibrary: MusicLibrary, settings: SettingsManager) {
        self.audioPlayer = audioPlayer
        self.musicLibrary = musicLibrary
        guard librarySubscription == nil else { return }
        audioPlayer.onPlaybackCounted = { [weak musicLibrary] songID in
            musicLibrary?.recordQualifiedPlayback(for: songID)
        }
        librarySubscription = musicLibrary.$songs
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak audioPlayer] songs in
                guard let self, let audioPlayer else { return }
                audioPlayer.refreshLibrarySongs(songs)
                if !self.didRestorePlaybackSession, !songs.isEmpty {
                    audioPlayer.restoreLastSession(from: songs)
                    self.didRestorePlaybackSession = true
                }
            }
        mcpService.configure(audioPlayer: audioPlayer, musicLibrary: musicLibrary, settings: settings)
        mcpSettingsSubscription = settings.$mcpEnabled.combineLatest(settings.$mcpRequiresToken)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled, requiresToken in
                self?.mcpService.update(enabled: enabled, requiresToken: requiresToken)
            }
        languageSubscription = settings.$language
            .receive(on: DispatchQueue.main)
            .sink { [weak self] language in
                self?.mainMenuLocalizer.setLanguage(language.resolved)
            }
        mainMenuLocalizer.start(language: settings.effectiveLanguage)
    }

    func applicationWillTerminate(_ notification: Notification) {
        mainMenuLocalizer.stop()
        musicLibrary?.shutdownArtworkMaintenance()
        mcpService.update(enabled: false, requiresToken: true)
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(menuItem(
            title: L10n.current(.previous),
            symbolName: "backward.fill",
            action: #selector(playPrevious),
            isEnabled: canNavigatePlayback
        ))
        let isPlaying = audioPlayer?.isPlaying == true
        menu.addItem(menuItem(
            title: L10n.current(isPlaying ? .pause : .play),
            symbolName: isPlaying ? "pause.fill" : "play.fill",
            action: #selector(togglePlayback),
            isEnabled: audioPlayer?.currentSong != nil
        ))
        menu.addItem(menuItem(
            title: L10n.current(.next),
            symbolName: "forward.fill",
            action: #selector(playNext),
            isEnabled: canNavigatePlayback
        ))
        menu.addItem(.separator())
        menu.addItem(menuItem(
            title: L10n.current(.shuffle),
            symbolName: "shuffle",
            action: #selector(shuffleSongs),
            isEnabled: musicLibrary?.songs.isEmpty == false
        ))
        return menu
    }

    private var canNavigatePlayback: Bool {
        audioPlayer?.currentSong != nil || audioPlayer?.queue.isEmpty == false
    }

    private func menuItem(
        title: String,
        symbolName: String,
        action: Selector,
        isEnabled: Bool
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = isEnabled
        item.image = symbolImage(named: symbolName, accessibilityDescription: title)
        return item
    }

    private func symbolImage(named symbolName: String, accessibilityDescription: String) -> NSImage? {
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)
        image?.isTemplate = true
        return image
    }

    @objc private func playPrevious() {
        audioPlayer?.previous()
    }

    @objc private func togglePlayback() {
        audioPlayer?.togglePlayPause()
    }

    @objc private func playNext() {
        audioPlayer?.next()
    }

    @objc private func shuffleSongs() {
        guard let songs = musicLibrary?.songs, !songs.isEmpty else { return }
        audioPlayer?.shuffle(songs: songs)
    }
}

struct PlaybackSpaceKeyHandler: NSViewRepresentable {
    @EnvironmentObject private var audioPlayer: AudioPlayer

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> HostView {
        let view = HostView()
        context.coordinator.audioPlayer = audioPlayer
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: HostView, context: Context) {
        context.coordinator.audioPlayer = audioPlayer
    }

    static func dismantleNSView(_ nsView: HostView, coordinator: Coordinator) {
        coordinator.detach()
        nsView.coordinator = nil
    }

    final class HostView: NSView {
        weak var coordinator: Coordinator?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            coordinator?.attach(to: window)
        }
    }

    final class Coordinator: NSResponder {
        weak var audioPlayer: AudioPlayer?
        private weak var window: NSWindow?

        func attach(to window: NSWindow?) {
            guard self.window !== window else { return }
            detach()
            guard let window else { return }

            self.window = window
            // Place playback after the window so focused controls handle their own keys first.
            nextResponder = window.nextResponder
            window.nextResponder = self
        }

        func detach() {
            var responder: NSResponder? = window
            while let current = responder {
                if current.nextResponder === self {
                    current.nextResponder = nextResponder
                    break
                }
                responder = current.nextResponder
            }
            nextResponder = nil
            window = nil
        }

        override func keyDown(with event: NSEvent) {
            let modifiers = event.modifierFlags
                .intersection(.deviceIndependentFlagsMask)
                .subtracting(.capsLock)

            guard event.charactersIgnoringModifiers == " ",
                  modifiers.isEmpty,
                  let window,
                  event.window === window,
                  window.isKeyWindow,
                  let audioPlayer,
                  audioPlayer.currentSong != nil else {
                super.keyDown(with: event)
                return
            }

            if !event.isARepeat {
                audioPlayer.togglePlayPause()
            }
        }
    }
}

@MainActor
private final class MainMenuLocalizer {
    private var language: AppLanguage = .system.resolved
    private var menuTrackingObserver: NSObjectProtocol?
    private var appActiveObserver: NSObjectProtocol?

    func start(language: AppLanguage) {
        self.language = language
        if menuTrackingObserver == nil {
            menuTrackingObserver = NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let menu = notification.object as? NSMenu
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let menu {
                        self.localize(menu: menu)
                    } else {
                        self.apply()
                    }
                }
            }
        }
        if appActiveObserver == nil {
            appActiveObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.apply()
                }
            }
        }
        DispatchQueue.main.async { [weak self] in
            self?.apply()
        }
    }

    func setLanguage(_ language: AppLanguage) {
        self.language = language
        apply()
        DispatchQueue.main.async { [weak self] in
            self?.apply()
        }
    }

    func stop() {
        if let menuTrackingObserver {
            NotificationCenter.default.removeObserver(menuTrackingObserver)
            self.menuTrackingObserver = nil
        }
        if let appActiveObserver {
            NotificationCenter.default.removeObserver(appActiveObserver)
            self.appActiveObserver = nil
        }
    }

    private func apply() {
        guard let mainMenu = NSApp.mainMenu else { return }
        localize(menu: mainMenu)
    }

    private func localize(menu: NSMenu) {
        let isChinese = language == .chinese
        let appName = AppConfiguration.displayName

        for item in menu.items {
            if let localized = localizedTitle(for: item, appName: appName, isChinese: isChinese) {
                item.title = localized
                if let submenu = item.submenu, item.menu === NSApp.mainMenu {
                    submenu.title = localized
                } else if let submenu = item.submenu, Self.submenuTitlePairs.contains(where: { $0.en == submenu.title || $0.zh == submenu.title }) {
                    submenu.title = localized
                }
            }
            if let submenu = item.submenu {
                localize(menu: submenu)
            }
        }
    }

    private func localizedTitle(for item: NSMenuItem, appName: String, isChinese: Bool) -> String? {
        if let action = item.action {
            switch action {
            case #selector(NSApplication.orderFrontStandardAboutPanel(_:)):
                return isChinese ? "关于 \(appName)" : "About \(appName)"
            case #selector(NSApplication.hide(_:)):
                return isChinese ? "隐藏 \(appName)" : "Hide \(appName)"
            case #selector(NSApplication.hideOtherApplications(_:)):
                return isChinese ? "隐藏其他" : "Hide Others"
            case #selector(NSApplication.unhideAllApplications(_:)):
                return isChinese ? "全部显示" : "Show All"
            case #selector(NSApplication.terminate(_:)):
                return isChinese ? "退出 \(appName)" : "Quit \(appName)"
            case #selector(NSWindow.performClose(_:)):
                return isChinese ? "关闭" : "Close"
            case #selector(NSWindow.performMiniaturize(_:)):
                return isChinese ? "最小化" : "Minimize"
            case #selector(NSWindow.performZoom(_:)):
                return isChinese ? "缩放" : "Zoom"
            case #selector(NSApplication.arrangeInFront(_:)):
                return isChinese ? "前置全部窗口" : "Bring All to Front"
            case #selector(NSApplication.showHelp(_:)):
                return isChinese ? "\(appName) 帮助" : "\(appName) Help"
            case Selector(("showSettingsWindow:")):
                return isChinese ? "设置…" : "Settings…"
            case Selector(("undo:")):
                return isChinese ? "撤销" : "Undo"
            case Selector(("redo:")):
                return isChinese ? "重做" : "Redo"
            case #selector(NSText.cut(_:)):
                return isChinese ? "剪切" : "Cut"
            case #selector(NSText.copy(_:)):
                return isChinese ? "拷贝" : "Copy"
            case #selector(NSText.paste(_:)):
                return isChinese ? "粘贴" : "Paste"
            case #selector(NSTextView.pasteAsPlainText(_:)):
                return isChinese ? "粘贴并匹配样式" : "Paste and Match Style"
            case #selector(NSText.delete(_:)):
                return isChinese ? "删除" : "Delete"
            case #selector(NSResponder.selectAll(_:)):
                return isChinese ? "全选" : "Select All"
            case #selector(NSWindow.runToolbarCustomizationPalette(_:)):
                return isChinese ? "自定工具栏…" : "Customize Toolbar…"
            case #selector(NSApplication.orderFrontCharacterPalette(_:)):
                return isChinese ? "表情与符号" : "Emoji & Symbols"
            case Selector(("startDictation:")):
                return isChinese ? "开始听写…" : "Start Dictation…"
            case #selector(NSWindow.toggleTabOverview(_:)):
                return isChinese ? "显示所有标签页" : "Show All Tabs"
            case #selector(NSWindow.selectNextTab(_:)):
                return isChinese ? "显示下一个标签页" : "Show Next Tab"
            case #selector(NSWindow.selectPreviousTab(_:)):
                return isChinese ? "显示上一个标签页" : "Show Previous Tab"
            case #selector(NSWindow.moveTabToNewWindow(_:)):
                return isChinese ? "将标签页移到新窗口" : "Move Tab to New Window"
            case #selector(NSWindow.mergeAllWindows(_:)):
                return isChinese ? "合并所有窗口" : "Merge All Windows"
            default:
                break
            }
        }

        let currentTitle = item.title
        if let pair = Self.titlePairs.first(where: { $0.en == currentTitle || $0.zh == currentTitle }) {
            return isChinese ? pair.zh : pair.en
        }
        return nil
    }

    private struct TitlePair {
        let en: String
        let zh: String
    }

    private static let submenuTitlePairs: [TitlePair] = [
        TitlePair(en: "File", zh: "文件"),
        TitlePair(en: "Edit", zh: "编辑"),
        TitlePair(en: "View", zh: "显示"),
        TitlePair(en: "Window", zh: "窗口"),
        TitlePair(en: "Help", zh: "帮助"),
        TitlePair(en: "Services", zh: "服务"),
        TitlePair(en: "Find", zh: "查找"),
        TitlePair(en: "Spelling and Grammar", zh: "拼写和语法"),
        TitlePair(en: "Substitutions", zh: "替换"),
        TitlePair(en: "Transformations", zh: "转换"),
        TitlePair(en: "Speech", zh: "语音"),
        TitlePair(en: "Move & Resize", zh: "移动与调整大小")
    ]

    private static let titlePairs: [TitlePair] = submenuTitlePairs + [
        TitlePair(en: "Settings…", zh: "设置…"),
        TitlePair(en: "Preferences…", zh: "设置…"),
        TitlePair(en: "New Window", zh: "新建窗口"),
        TitlePair(en: "Close", zh: "关闭"),
        TitlePair(en: "Close All", zh: "全部关闭"),
        TitlePair(en: "Close Window", zh: "关闭窗口"),
        TitlePair(en: "Show Sidebar", zh: "显示边栏"),
        TitlePair(en: "Hide Sidebar", zh: "隐藏边栏"),
        TitlePair(en: "Show Toolbar", zh: "显示工具栏"),
        TitlePair(en: "Hide Toolbar", zh: "隐藏工具栏"),
        TitlePair(en: "Customize Toolbar…", zh: "自定工具栏…"),
        TitlePair(en: "Show Tab Bar", zh: "显示标签页栏"),
        TitlePair(en: "Hide Tab Bar", zh: "隐藏标签页栏"),
        TitlePair(en: "Enter Full Screen", zh: "进入全屏幕"),
        TitlePair(en: "Exit Full Screen", zh: "退出全屏幕"),
        TitlePair(en: "Fill", zh: "填充"),
        TitlePair(en: "Center", zh: "居中"),
        TitlePair(en: "Tile Window to Left of Screen", zh: "将窗口拼贴到屏幕左侧"),
        TitlePair(en: "Tile Window to Right of Screen", zh: "将窗口拼贴到屏幕右侧"),
        TitlePair(en: "Replace Tiled Window", zh: "替换拼贴窗口"),
        TitlePair(en: "Remove Window from Set", zh: "从窗口组中移除窗口"),
        TitlePair(en: "Find…", zh: "查找…"),
        TitlePair(en: "Find and Replace…", zh: "查找和替换…"),
        TitlePair(en: "Find Next", zh: "查找下一个"),
        TitlePair(en: "Find Previous", zh: "查找上一个"),
        TitlePair(en: "Use Selection for Find", zh: "查找所选内容"),
        TitlePair(en: "Jump to Selection", zh: "跳到所选内容"),
        TitlePair(en: "Show Spelling and Grammar", zh: "显示拼写和语法"),
        TitlePair(en: "Check Document Now", zh: "立即检查文稿"),
        TitlePair(en: "Check Spelling While Typing", zh: "键入时检查拼写"),
        TitlePair(en: "Check Grammar With Spelling", zh: "检查拼写和语法"),
        TitlePair(en: "Correct Spelling Automatically", zh: "自动纠正拼写"),
        TitlePair(en: "Show Substitutions", zh: "显示替换"),
        TitlePair(en: "Smart Copy/Paste", zh: "智能拷贝/粘贴"),
        TitlePair(en: "Smart Quotes", zh: "智能引号"),
        TitlePair(en: "Smart Dashes", zh: "智能破折号"),
        TitlePair(en: "Smart Links", zh: "智能链接"),
        TitlePair(en: "Data Detectors", zh: "数据检测器"),
        TitlePair(en: "Text Replacement", zh: "文本替换"),
        TitlePair(en: "Make Upper Case", zh: "变为大写"),
        TitlePair(en: "Make Lower Case", zh: "变为小写"),
        TitlePair(en: "Capitalize", zh: "首字母大写"),
        TitlePair(en: "Start Speaking", zh: "开始朗读"),
        TitlePair(en: "Stop Speaking", zh: "停止朗读")
    ]
}
