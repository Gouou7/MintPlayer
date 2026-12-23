import SwiftUI

struct OperationErrorView: View {
    @Environment(SettingsManager.self) private var settings
    let message: String
    let retry: () -> Void
    let dismiss: () -> Void
    @State private var showsDetails = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(String(message.prefix(while: { !$0.isNewline }))).font(.callout).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(settings.text(.showDetails)) { showsDetails = true }
                .popover(isPresented: $showsDetails) {
                    ScrollView { Text(message).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() }
                        .frame(width: 420, height: 240)
                }
            Button(settings.text(.retry), action: retry)
            Button(action: dismiss) { Label(settings.text(.close), systemImage: "xmark") }
                .labelStyle(.iconOnly)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct PlaybackErrorView: View {
    @Environment(AudioPlayer.self) private var audioPlayer

    var body: some View {
        if let message = audioPlayer.playbackError {
            OperationErrorView(message: message, retry: audioPlayer.retryPlayback) {
                audioPlayer.playbackError = nil
            }
        }
    }
}

struct LibraryActivityView: View {
    @Environment(AudioPlayer.self) private var audioPlayer
    @Environment(MusicLibrary.self) private var musicLibrary

    private var hasBanner: Bool {
        musicLibrary.lastScanError != nil || audioPlayer.playbackError != nil
    }

    var body: some View {
        if hasBanner {
            VStack(spacing: 8) {
                if let message = musicLibrary.lastScanError {
                    OperationErrorView(message: message, retry: musicLibrary.retryFailedOperations) {
                        musicLibrary.lastScanError = nil
                    }
                }
                PlaybackErrorView()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
