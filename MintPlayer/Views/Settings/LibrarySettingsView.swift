import SwiftUI
import AppKit

struct LibrarySettingsView: View {
    @Environment(SettingsManager.self) private var settings
    @Environment(MusicLibrary.self) private var musicLibrary
    @Environment(MCPServiceController.self) private var mcpService

    @State private var showFolderPicker = false
    @State private var pendingLibraryURL: URL?
    @State private var pendingLibraryName = ""
    @State private var isAddLibraryAlertPresented = false
    @State private var folderPendingDeletion: MusicLibrarySource?
    @State private var mcpCopyError: String?

    var body: some View {
        @Bindable var settings = settings

        Form {
            if let message = musicLibrary.lastScanError {
                Section {
                    OperationErrorView(message: message, retry: musicLibrary.retryFailedOperations) {
                        musicLibrary.lastScanError = nil
                    }
                }
            }
            appearanceSettings(settings: settings)
            playbackSettings(settings: settings)
            mcpSettings(settings: settings)
            librarySettings
            aboutSettings
        }
        .formStyle(.grouped)
        .scrollEdgeEffectStyle(.automatic, for: .top)
        .scrollEdgeEffectHidden(false, for: .top)
        .frame(minWidth: 620, minHeight: 640)
        .background {
            WindowFrameObserver(windowKind: .settings)
                .frame(width: 0, height: 0)
        }
        .alert(settings.text(.addMusicLibrary), isPresented: $isAddLibraryAlertPresented) {
            TextField(settings.text(.name), text: $pendingLibraryName)
            Button(settings.text(.add)) {
                confirmAddLibrary()
            }
            .disabled(pendingLibraryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(settings.text(.cancel), role: .cancel) {
                pendingLibraryURL = nil
                pendingLibraryName = ""
            }
        } message: {
            Text(settings.text(.enterLibraryName))
        }
        .confirmationDialog(
            settings.text(.deleteFolderQuestion),
            isPresented: folderDeletionConfirmationBinding,
            titleVisibility: .visible,
            presenting: folderPendingDeletion
        ) { source in
            Button(settings.text(.deleteFolder), role: .destructive) {
                musicLibrary.removeLibrarySource(id: source.id)
                folderPendingDeletion = nil
            }
            Button(settings.text(.cancel), role: .cancel) {
                folderPendingDeletion = nil
            }
        } message: { source in
            Text(settings.text(.deleteFolderMessage, source.name))
        }
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                pendingLibraryURL = url
                pendingLibraryName = url.lastPathComponent
                isAddLibraryAlertPresented = true
            case .failure(let error):
                print("Error picking folder: \(error)")
            }
        }
    }

    private func appearanceSettings(settings: SettingsManager) -> some View {
        @Bindable var settings = settings
        return Section(settings.text(.appearance)) {
            Picker(selection: $settings.theme) {
                ForEach(ThemeMode.allCases, id: \.self) { theme in
                    Text(themeTitle(theme))
                        .tag(theme)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.text(.interfaceTheme))
                    Text(settings.text(.themeDescription))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Picker(selection: $settings.language) {
                ForEach([AppLanguage.system, .chinese, .english], id: \.self) { language in
                    Text(languageTitle(language))
                        .tag(language)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.text(.language))
                    Text(settings.text(.languageDescription))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func playbackSettings(settings: SettingsManager) -> some View {
        @Bindable var settings = settings
        return Section(settings.text(.playbackPage)) {
            Picker(selection: $settings.lyricsPresentationMode) {
                ForEach(LyricsPresentationMode.allCases, id: \.self) { mode in
                    Text(lyricsPresentationModeTitle(mode))
                        .tag(mode)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.text(.lyricsPresentation))
                    Text(settings.text(.lyricsPresentationDescription))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Picker(selection: $settings.lyricsBackgroundStyle) {
                ForEach(LyricsBackgroundStyle.allCases, id: \.self) { style in
                    Text(settings.text(style.titleKey)).tag(style)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.text(.lyricsBackground))
                    Text(settings.text(.lyricsBackgroundDescription))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $settings.lyricsBlurEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.text(.lyricsBlurEffect))
                    Text(settings.text(.lyricsBlurDescription))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var librarySettings: some View {
        Section(settings.text(.library)) {
            Button {
                showFolderPicker = true
            } label: {
                Label(settings.text(.addMusicFolder), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)

            if musicLibrary.librarySources.isEmpty {
                ContentUnavailableView(
                    settings.text(.noMusicLibraries),
                    systemImage: "folder",
                    description: Text(settings.text(.addFolderDescription))
                )
                .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                ForEach(musicLibrary.librarySources) { source in
                    VStack(alignment: .leading, spacing: 8) {
                        librarySourceRow(source)

                        let blockedSongs = musicLibrary.blockedSongs(in: source)
                        if !blockedSongs.isEmpty {
                            blockedSongsList(blockedSongs)
                                .padding(.leading, 40)
                        }
                    }
                }
            }

            Button {
                musicLibrary.rescanAllLibraries()
            } label: {
                Label(settings.text(.rescanAll), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .disabled(musicLibrary.librarySources.isEmpty || musicLibrary.isScanning)
        }
    }

    private func mcpSettings(settings: SettingsManager) -> some View {
        @Bindable var settings = settings
        return Section(settings.text(.mcpSection)) {
            Toggle(isOn: $settings.mcpEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.text(.mcpEnable))
                    Text(settings.text(.mcpDescription))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $settings.mcpRequiresToken) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.text(.mcpRequireToken))
                    Text(settings.text(.mcpRequireTokenDescription))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Text(settings.text(.mcpStatus))
                        .font(.body.weight(.semibold))

                    HStack(spacing: 6) {
                        Circle()
                            .fill(mcpStatusColor)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(mcpStatusText)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(mcpStatusColor)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Text(mcpService.command)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)

                    Button {
                        copyToPasteboard(mcpService.command)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(settings.text(.mcpCopyCommand))
                    .accessibilityLabel(settings.text(.mcpCopyCommand))
                }

                if case .failed(let message) = mcpService.status {
                    HStack(spacing: 12) {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer(minLength: 8)
                        Button(settings.text(.retry), action: mcpService.retry)
                    }
                }
            }

            if settings.mcpEnabled {
                if settings.mcpRequiresToken {
                    HStack {
                        Button(settings.text(.mcpCopyToken)) {
                            do { copyToPasteboard(try mcpService.copyToken()) }
                            catch { mcpCopyError = error.localizedDescription }
                        }
                        Button(settings.text(.mcpRotateToken)) {
                            mcpService.rotateToken()
                        }
                        .help(settings.text(.mcpRotateTokenHint))
                        .accessibilityHint(settings.text(.mcpRotateTokenHint))
                    }
                }
                Text(settings.text(settings.mcpRequiresToken ? .mcpAuthenticationHint : .mcpNoAuthenticationHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let mcpCopyError {
                    Text(mcpCopyError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if let operationError = mcpService.operationError {
                    Text(operationError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var mcpStatusText: String {
        switch mcpService.status {
        case .off: return settings.text(.mcpOff)
        case .starting: return settings.text(.mcpStarting)
        case .running: return settings.text(.mcpRunning)
        case .failed: return settings.text(.mcpFailed)
        }
    }

    private var mcpStatusColor: Color {
        switch mcpService.status {
        case .off: return .gray
        case .starting, .failed: return .orange
        case .running: return .green
        }
    }

    private func copyToPasteboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        mcpCopyError = nil
    }

    private func librarySourceRow(_ source: MusicLibrarySource) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "folder.fill")
                .font(.system(size: 24, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(source.name)
                            .font(.body.weight(.medium))

                        Text(source.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)

                    if source.isScanning {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if source.isScanning {
                    Text(settings.text(.scanningFiles, musicLibrary.scanProgress[source.id] ?? 0))
                        .font(.caption).foregroundStyle(.secondary)
                } else if let message = musicLibrary.sourceErrors[source.id] {
                    Label(settings.text(.folderUnavailable), systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                        .help(message)
                }

                if let lastScanned = source.lastScanned {
                    Text(settings.text(.lastScanned, formattedDate(lastScanned)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                musicLibrary.scanLibrarySource(source)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(source.isScanning)
            .help(settings.text(.rescan))
            .accessibilityLabel(settings.text(.rescan))

            Button(role: .destructive) {
                folderPendingDeletion = source
            } label: {
                Image(systemName: "trash.fill")
            }
            .buttonStyle(.borderless)
            .help(settings.text(.deleteFolder))
            .accessibilityLabel(settings.text(.deleteFolder))
        }
        .padding(.vertical, 4)
        .mintRowHover()
    }

    private func blockedSongsList(_ songs: [BlockedSong]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(settings.text(.blockedSongs), systemImage: "eye.slash")
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)

            ForEach(songs) { song in
                blockedSongRow(song)
            }
        }
    }

    private func blockedSongRow(_ song: BlockedSong) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "music.note")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)

                Text(settings.songSubtitle(artist: song.artist, album: song.album))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                musicLibrary.unblockSong(song)
            } label: {
                Label(settings.text(.unblock), systemImage: "eye")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help(settings.text(.unblockSong))
        }
        .padding(.vertical, 3)
        .mintRowHover()
    }

    private var aboutSettings: some View {
        Section(settings.text(.about)) {
            HStack(spacing: 14) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                    .clipShape(.rect(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 4) {
                    Text(AppConfiguration.displayName)
                        .font(.headline)
                    Text(settings.versionText)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.vertical, 4)
        }
    }

    private var folderDeletionConfirmationBinding: Binding<Bool> {
        Binding(
            get: { folderPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    folderPendingDeletion = nil
                }
            }
        )
    }

    private func confirmAddLibrary() {
        let trimmedName = pendingLibraryName.trimmingCharacters(in: .whitespacesAndNewlines)
        defer {
            pendingLibraryURL = nil
            pendingLibraryName = ""
        }
        guard let url = pendingLibraryURL, !trimmedName.isEmpty else { return }
        musicLibrary.addLibrarySource(name: trimmedName, path: url.path)
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private func themeTitle(_ theme: ThemeMode) -> String {
        switch theme {
        case .system:
            return settings.text(.systemTheme)
        case .light:
            return settings.text(.lightTheme)
        case .dark:
            return settings.text(.darkTheme)
        }
    }

    private func languageTitle(_ language: AppLanguage) -> String {
        switch language {
        case .system:
            return settings.text(.systemLanguage)
        case .english:
            return settings.text(.englishLanguage)
        case .chinese:
            return settings.text(.chineseLanguage)
        }
    }

    private func lyricsPresentationModeTitle(_ mode: LyricsPresentationMode) -> String {
        switch mode {
        case .embedded:
            return settings.text(.embeddedLyrics)
        case .separateWindow:
            return settings.text(.separateLyricsWindow)
        }
    }
}
