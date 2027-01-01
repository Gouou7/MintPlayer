import Foundation
import CoreFoundation

struct LyricWord: Hashable {
    let time: TimeInterval
    let text: String
}

struct LyricLine: Identifiable, Hashable {
    let id: Int
    let time: TimeInterval
    let rawTime: String
    let text: String
    let translation: String?
    var words: [LyricWord] = []

    var isInterlude: Bool { text.isEmpty }
}

enum LyricsLoadState {
    case loading
    case missing(URL)
    case failed(String)
    case plainText([String])
    case synced([LyricLine])
}

enum LyricsTextEncoding: String, CaseIterable {
    case automatic, utf8, utf16, gb18030, big5

    var titleKey: L10n.Key {
        switch self {
        case .automatic: return .automaticEncoding
        case .utf8: return .utf8Encoding
        case .utf16: return .utf16Encoding
        case .gb18030: return .gb18030Encoding
        case .big5: return .big5Encoding
        }
    }

    var stringEncoding: String.Encoding? {
        switch self {
        case .automatic: return nil
        case .utf8: return .utf8
        case .utf16: return .utf16
        case .gb18030:
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            ))
        case .big5:
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.big5.rawValue)
            ))
        }
    }
}

enum LyricsService {
    private struct TimedText {
        let time: TimeInterval
        let rawTime: String
        let text: String
        let words: [LyricWord]
    }

    @concurrent
    static func loadLyrics(
        for song: Song,
        fileURL: URL? = nil,
        timingOffset: TimeInterval = 0,
        encoding: LyricsTextEncoding = .automatic
    ) async -> LyricsLoadState {
        guard !Task.isCancelled else { return .loading }
        let lyricsURL = fileURL ?? lyricsURL(for: song)
        guard FileManager.default.fileExists(atPath: lyricsURL.path) else {
            return fileURL == nil ? .missing(lyricsURL) : .failed(L10n.current(.selectedLyricsMissing, lyricsURL.lastPathComponent))
        }
        
        do {
            let data = try Data(contentsOf: lyricsURL)
            guard !Task.isCancelled else { return .loading }
            let decoded: String?
            if let explicitEncoding = encoding.stringEncoding {
                decoded = String(data: data, encoding: explicitEncoding)
            } else {
                decoded = string(from: data)
            }
            guard let content = decoded else {
                return .failed(L10n.current(.lyricsEncodingFailed))
            }

            guard !Task.isCancelled else { return .loading }
            return parse(content, timingOffset: timingOffset)
        } catch {
            return .failed(L10n.current(.lyricsFileReadFailed, error.localizedDescription))
        }
    }
    
    static func lyricsURL(for song: Song) -> URL {
        URL(fileURLWithPath: song.path)
            .deletingPathExtension()
            .appendingPathExtension("lrc")
    }
    
    private static func string(from data: Data) -> String? {
        let bytes = Array(data.prefix(4))
        if bytes.starts(with: [0xFF, 0xFE, 0x00, 0x00]) || bytes.starts(with: [0x00, 0x00, 0xFE, 0xFF]) {
            return String(data: data, encoding: .utf32)
        }
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        // LRC timestamps begin with ASCII, which also identifies BOM-less UTF-16 byte order.
        if bytes.count >= 2, data.count.isMultiple(of: 2) {
            if bytes[0] == 0 { return String(data: data, encoding: .utf16BigEndian) }
            if bytes[1] == 0 { return String(data: data, encoding: .utf16LittleEndian) }
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        let encodings = [LyricsTextEncoding.gb18030, .big5].compactMap(\.stringEncoding)
            + [String.Encoding.windowsCP1252, .isoLatin1]
        for encoding in encodings {
            if let text = String(data: data, encoding: encoding) { return text }
        }
        return nil
    }

    private static func parse(_ content: String, timingOffset: TimeInterval) -> LyricsLoadState {
        let lines = content.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: .newlines)
        let offsetRegex = try? NSRegularExpression(pattern: #"^\[offset\s*:\s*([+-]?\d+)\s*\]$"#, options: .caseInsensitive)
        var fileOffset: TimeInterval = 0
        for rawLine in lines {
            guard !Task.isCancelled else { return .loading }
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = offsetRegex?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let range = Range(match.range(at: 1), in: line), let value = Double(line[range]), value.isFinite {
                fileOffset = value / 1000
            }
        }
        let timestampPattern = #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#
        let wordPattern = #"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>"#
        guard let timestampRegex = try? NSRegularExpression(pattern: timestampPattern),
              let wordRegex = try? NSRegularExpression(pattern: wordPattern) else {
            return .failed(L10n.current(.lyricsParsingFailed))
        }
        
        var timedLines: [TimedText] = []
        var plainLines: [String] = []
        
        for rawLine in lines {
            guard !Task.isCancelled else { return .loading }
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            let matches = timestampRegex.matches(in: line, range: nsRange)
            
            if matches.isEmpty {
                if !isMetadataLine(line) {
                    plainLines.append(line)
                }
                continue
            }
            
            let content = timestampRegex
                .stringByReplacingMatches(in: line, range: nsRange, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let anchor = matches.first.flatMap { timeInterval(from: $0, in: line) }
            let parsed = parseWords(in: content, regex: wordRegex, lineTime: anchor ?? 0)

            for match in matches {
                guard
                    let time = timeInterval(from: match, in: line),
                    let rawTimeRange = Range(match.range(at: 0), in: line)
                else {
                    continue
                }
                let rawTime = String(line[rawTimeRange])
                let shift = time - (anchor ?? time) - fileOffset + timingOffset
                let words = parsed.words.map { LyricWord(time: $0.time + shift, text: $0.text) }
                timedLines.append(TimedText(time: time, rawTime: rawTime, text: parsed.text, words: words))
            }
        }
        
        // Stable sorting keeps original and translated lines in file order.
        let sorted = timedLines.sorted { $0.time < $1.time }
        var syncedLines: [LyricLine] = []
        var index = 0
        while index < sorted.count {
            guard !Task.isCancelled else { return .loading }
            let timestamp = sorted[index]
            var textLines: [TimedText] = []
            while index < sorted.count, sorted[index].time == timestamp.time {
                if !sorted[index].text.isEmpty {
                    textLines.append(sorted[index])
                }
                index += 1
            }

            let time = timestamp.time - fileOffset + timingOffset
            if textLines.isEmpty {
                guard syncedLines.last?.isInterlude == false else { continue }
            } else if syncedLines.isEmpty, time > 5 {
                syncedLines.append(LyricLine(id: 0, time: 0, rawTime: "[00:00]", text: "", translation: nil))
            }

            syncedLines.append(LyricLine(
                id: syncedLines.count,
                time: time,
                rawTime: timestamp.rawTime,
                text: textLines.first?.text ?? "",
                translation: textLines.count > 1 ? textLines.dropFirst().map(\.text).joined(separator: "\n") : nil,
                words: textLines.first?.words ?? []
            ))
        }

        return syncedLines.isEmpty ? .plainText(plainLines) : .synced(syncedLines)
    }

    private static func parseWords(
        in text: String, regex: NSRegularExpression, lineTime: TimeInterval
    ) -> (text: String, words: [LyricWord]) {
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return (text, []) }

        var words: [LyricWord] = []
        var position = text.startIndex
        var time = lineTime
        var previousWordTime: TimeInterval?
        var timesAreOrdered = true
        for match in matches {
            guard let range = Range(match.range, in: text),
                  let nextTime = timeInterval(from: match, in: text) else { continue }
            if position < range.lowerBound {
                let start = previousWordTime == nil ? min(time, nextTime) : time
                words.append(LyricWord(time: start, text: String(text[position..<range.lowerBound])))
            }
            if let previousWordTime, nextTime < previousWordTime { timesAreOrdered = false }
            previousWordTime = nextTime
            time = nextTime
            position = range.upperBound
        }
        if position < text.endIndex {
            words.append(LyricWord(time: time, text: String(text[position...])))
        }
        let plainText = words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return (plainText, timesAreOrdered && !plainText.isEmpty ? words : [])
    }
    
    private static func timeInterval(from match: NSTextCheckingResult, in line: String) -> TimeInterval? {
        guard
            let minuteRange = Range(match.range(at: 1), in: line),
            let secondRange = Range(match.range(at: 2), in: line),
            let minutes = TimeInterval(line[minuteRange]),
            let seconds = TimeInterval(line[secondRange])
        else {
            return nil
        }
        
        var fraction: TimeInterval = 0
        if let fractionRange = Range(match.range(at: 3), in: line) {
            let fractionText = String(line[fractionRange])
            if let fractionValue = TimeInterval(fractionText) {
                fraction = fractionValue / pow(10, TimeInterval(fractionText.count))
            }
        }
        
        return minutes * 60 + seconds + fraction
    }
    
    private static func isMetadataLine(_ line: String) -> Bool {
        line.hasPrefix("[") && line.hasSuffix("]") && line.contains(":")
    }
}
