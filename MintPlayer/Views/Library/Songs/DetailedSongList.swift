import SwiftUI

struct DetailedSongList: View {
    @Environment(AudioPlayer.self) private var audioPlayer

    let songs: [Song]
    var columnPreferenceScope: NativeSongTableView.ColumnPreferenceScope = .songs
    var bottomContentInset: CGFloat = 0
    var isVerticalScrollEnabled: Bool = true
    var playlistId: UUID?
    @Binding var selectedSongIDs: Set<Song.ID>
    @Binding var sortOrder: [KeyPathComparator<Song>]

    var body: some View {
        NativeSongTableView(
            songs: songs,
            style: .detailed,
            columnPreferenceScope: columnPreferenceScope,
            bottomContentInset: bottomContentInset,
            isVerticalScrollEnabled: isVerticalScrollEnabled,
            playlistId: playlistId,
            selectedSongIDs: $selectedSongIDs,
            sortOrder: $sortOrder,
            onPlay: { song, queue in audioPlayer.play(song: song, in: queue) },
            onPlayNext: audioPlayer.playNext,
            onAddToQueue: audioPlayer.addToQueue
        )
    }
}
