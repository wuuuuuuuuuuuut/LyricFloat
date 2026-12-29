import Foundation

extension Lyrics {
    /// Appends translated lines to the main lines they belong to.
    ///
    /// Providers (NetEase, QQ Music, AMLL) deliver translations as a separate
    /// LRC with the same timestamps. Timestamps occasionally differ by a few
    /// hundredths of a second, so this attaches each translation line to its
    /// nearest main line when it is within `tolerance`.
    public func merging(translation: Lyrics, tolerance: TimeInterval = 0.5) -> Lyrics {
        guard !lines.isEmpty, !translation.lines.isEmpty else { return self }

        var texts = lines.map { $0.text.components(separatedBy: "\n") }
        var cursor = 0

        for translationLine in translation.lines {
            let trimmed = translationLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Translation files use placeholders such as "//" for untranslated lines.
            guard trimmed.contains(where: { $0.isLetter || $0.isNumber }) else { continue }

            while cursor + 1 < lines.count,
                  abs(lines[cursor + 1].time - translationLine.time)
                    < abs(lines[cursor].time - translationLine.time) {
                cursor += 1
            }

            guard abs(lines[cursor].time - translationLine.time) <= tolerance else { continue }
            if !texts[cursor].contains(trimmed) {
                texts[cursor].append(trimmed)
            }
        }

        return Lyrics(lines: lines.indices.map { index in
            LyricLine(time: lines[index].time, text: texts[index].joined(separator: "\n"))
        })
    }
}
