import AppKit
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct DroppedSongTransfer: Transferable {
    var songIDs: [Song.ID] = []
    var filePaths: [String] = []

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: SongDragPayload.songIDsContentType) { data in
            DroppedSongTransfer(songIDs: SongDragPayload.songIDs(from: data))
        }
        DataRepresentation(importedContentType: UTType(SongDragPayload.filenamesTypeIdentifier) ?? .data) { data in
            DroppedSongTransfer(filePaths: SongDragPayload.filePaths(fromFilenamesData: data))
        }
        DataRepresentation(importedContentType: .fileURL) { data in
            guard let url = URL(dataRepresentation: data, relativeTo: nil) else {
                return DroppedSongTransfer()
            }
            return DroppedSongTransfer(filePaths: [url.path])
        }
    }
}

enum SongDragPayload {
    static let songIDsTypeIdentifier = "dev.govo.mintplayer.song-ids"
    static let songIDsContentType = UTType(exportedAs: songIDsTypeIdentifier)
    static let filenamesTypeIdentifier = "NSFilenamesPboardType"

    static func pasteboardItem(for song: Song) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(song.id.uuidString, forType: NSPasteboard.PasteboardType(songIDsTypeIdentifier))
        item.setString(URL(fileURLWithPath: song.path).absoluteString, forType: .fileURL)

        if let filenamesData = filenamesData(for: [song]) {
            item.setData(filenamesData, forType: NSPasteboard.PasteboardType(filenamesTypeIdentifier))
        }

        return item
    }

    fileprivate static func songIDs(from data: Data) -> [Song.ID] {
        guard let string = String(data: data, encoding: .utf8) else { return [] }
        return string
            .split(whereSeparator: \.isNewline)
            .compactMap { UUID(uuidString: String($0)) }
    }

    private static func filenamesData(for songs: [Song]) -> Data? {
        let paths = songs.map(\.path)
        return try? PropertyListSerialization.data(fromPropertyList: paths, format: .binary, options: 0)
    }

    fileprivate static func filePaths(fromFilenamesData data: Data) -> [String] {
        guard let paths = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] else {
            return []
        }
        return paths
    }
}
