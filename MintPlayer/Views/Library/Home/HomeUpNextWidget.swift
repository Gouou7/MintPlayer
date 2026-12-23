import SwiftUI

struct HomeUpNextWidget: View {
    @EnvironmentObject private var audioPlayer: AudioPlayer
    @EnvironmentObject private var musicLibrary: MusicLibrary
    @EnvironmentObject private var settings: SettingsManager

    var showsHeader = true

    private let maxVisibleUpcomingSongs = 3

    private var upcomingSongs: [Song] {
        audioPlayer.upcomingSongs
    }

    private var totalPlayCount: Int {
        musicLibrary.songs.reduce(0) { $0 + $1.playCount }
    }

    var body: some View {
        if upcomingSongs.isEmpty {
            libraryOverviewContent
        } else {
            upNextContent
        }
    }

    private var upNextContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsHeader {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(settings.text(.upNext))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(upcomingSongs.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.bottom, 2)
            }

            let visibleSongs = Array(upcomingSongs.prefix(maxVisibleUpcomingSongs))
            VStack(spacing: 0) {
                ForEach(Array(visibleSongs.enumerated()), id: \.element.id) { index, song in
                    Button {
                        audioPlayer.play(song: song)
                    } label: {
                        HStack(spacing: 9) {
                            ArtworkImage(
                                path: song.coverPath,
                                cornerRadius: 6,
                                targetSize: CGSize(width: 26, height: 26)
                            )
                            .frame(width: 26, height: 26)
                            .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(song.title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(settings.artistName(song.artist))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(formattedDuration(song.duration))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 5)
                        .mintRowHover(cornerRadius: 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(song.title), \(settings.artistName(song.artist))")

                    if index < visibleSongs.count - 1 {
                        Rectangle()
                            .fill(Color.primary.opacity(0.06))
                            .frame(height: 1)
                            .padding(.leading, 39)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 15)
        .padding(.top, showsHeader ? 14 : 6)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var libraryOverviewContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsHeader {
                HStack(spacing: 6) {
                    Image(systemName: "music.note.house")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(settings.text(.libraryOverview))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
            }

            Grid(horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    statCell(value: musicLibrary.songs.count, label: settings.text(.songs))
                    statCell(value: musicLibrary.albumSummaries.count, label: settings.text(.albums))
                }
                GridRow {
                    statCell(
                        value: musicLibrary.favoriteSongs.count,
                        label: settings.text(.favorites),
                        usesAccent: musicLibrary.favoriteSongs.count > 0
                    )
                    statCell(value: totalPlayCount, label: settings.text(.totalPlays))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, showsHeader ? 14 : 8)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func statCell(value: Int, label: String, usesAccent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(usesAccent ? Color.accentColor : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func formattedDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = max(Int(duration.rounded()), 0)
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}
