import Foundation

/// One displayed lyric line, already on a timeline.
public struct LyricLine: Codable, Equatable, Sendable {
    public let time: TimeInterval
    public let text: String

    public init(time: TimeInterval, text: String) {
        self.time = time
        self.text = text
    }
}

/// A parsed, time-sorted lyric document.
public struct Lyrics: Codable, Equatable, Sendable {
    public let lines: [LyricLine]

    public init(lines: [LyricLine]) {
        self.lines = lines
    }

    public var isEmpty: Bool { lines.isEmpty }

    /// Index of the last line whose timestamp is `<= position`.
    public func index(at position: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        var low = 0
        var high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low == 0 ? nil : low - 1
    }

    /// The line before, at, and after `position`.
    /// Before the first line, `next` is the first line and `current` is nil.
    public func neighbors(at position: TimeInterval) -> (previous: LyricLine?, current: LyricLine?, next: LyricLine?) {
        guard !lines.isEmpty else { return (nil, nil, nil) }
        guard let index = index(at: position) else {
            return (nil, nil, lines[0])
        }
        return (
            previous: index > 0 ? lines[index - 1] : nil,
            current: lines[index],
            next: index + 1 < lines.count ? lines[index + 1] : nil
        )
    }
}

/// A deliberately forgiving parser for the LRC formats found in the wild.
///
/// Supported details:
/// - `[mm:ss.xx]`, `[mm:ss.xxx]`, and `[mm:ss:xx]` timestamps
/// - several timestamps at the start of one line
/// - `[offset:+500]` (positive shifts lyrics *earlier*, per common LRC usage)
/// - same-timestamp lines merged into one (for bilingual lyrics)
/// - enhanced `<mm:ss.xx>` word timestamps are stripped
public enum LRCParser {
    private struct Entry {
        let milliseconds: Double
        let text: String
        let sequence: Int
    }

    private static let timestampPattern = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#
    )
    private static let offsetPattern = try! NSRegularExpression(
        pattern: #"(?i)\[offset:\s*([+-]?\d+)\s*\]"#
    )
    private static let wordTimestampPattern = try! NSRegularExpression(
        pattern: #"<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>"#
    )

    public static func parse(_ source: String) -> Lyrics {
        var text = source
        if text.first == "\u{FEFF}" {
            text.removeFirst()
        }
        text = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var offsetMilliseconds = 0
        var entries: [Entry] = []
        var sequence = 0

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            if let offsetMatch = offsetPattern.firstMatch(in: line, range: fullRange) {
                let value = nsLine.substring(with: offsetMatch.range(at: 1))
                offsetMilliseconds = Int(value) ?? offsetMilliseconds
                continue
            }

            let matches = timestampPattern.matches(in: line, range: fullRange)
            guard !matches.isEmpty else { continue }

            // Strip all timing tags to recover the actual words.
            let withoutTags = NSMutableString(string: line)
            for match in matches.reversed() {
                withoutTags.deleteCharacters(in: match.range)
            }
            var lyricText = wordTimestampPattern.stringByReplacingMatches(
                in: withoutTags as String,
                options: [],
                range: NSRange(location: 0, length: withoutTags.length),
                withTemplate: ""
            )
            lyricText = lyricText.trimmingCharacters(in: .whitespacesAndNewlines)
            if lyricText.isEmpty { continue }

            for match in matches {
                let minutes = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(nsLine.substring(with: match.range(at: 2))) ?? 0

                var fraction = 0.0
                let fractionRange = match.range(at: 3)
                if fractionRange.location != NSNotFound {
                    let digits = nsLine.substring(with: fractionRange)
                    if let value = Double(digits) {
                        fraction = value / pow(10.0, Double(digits.count))
                    }
                }

                let time = minutes * 60.0 + seconds + fraction
                entries.append(Entry(milliseconds: time * 1000.0, text: lyricText, sequence: sequence))
                sequence += 1
            }
        }

        // LRC's offset tag: a positive value makes lyrics appear sooner.
        let shift = -Double(offsetMilliseconds)
        let shifted = entries.map {
            Entry(milliseconds: max(0, $0.milliseconds + shift), text: $0.text, sequence: $0.sequence)
        }
        let sorted = shifted.sorted { lhs, rhs in
            if lhs.milliseconds == rhs.milliseconds {
                return lhs.sequence < rhs.sequence
            }
            return lhs.milliseconds < rhs.milliseconds
        }

        // Same-timestamp lines are typically original text + translation.
        struct MergedLine {
            var milliseconds: Double
            var text: String
        }
        var merged: [MergedLine] = []
        for entry in sorted {
            if var last = merged.last, abs(last.milliseconds - entry.milliseconds) < 1.0 {
                if !last.text.components(separatedBy: "\n").contains(entry.text) {
                    last.text += "\n" + entry.text
                }
                merged[merged.count - 1] = last
            } else {
                merged.append(MergedLine(milliseconds: entry.milliseconds, text: entry.text))
            }
        }

        return Lyrics(lines: merged.map {
            LyricLine(time: $0.milliseconds / 1000.0, text: $0.text)
        })
    }
}
