import Foundation

/// Turns the community TTML lyric format (AMLL TTML DB / Apple-style timing)
/// into the same line-level `Lyrics` model used by the rest of the app.
///
/// We intentionally ignore word-level timings for now: every `<p>` becomes one
/// line at its `begin` time. Text inside `ttm:role="x-translation"` is appended
/// to the line; background vocals (`x-bg`) and romanization (`x-roman`) are
/// skipped so they don't pollute the main lyrics.
public enum TTMLParser {
    public static func parse(_ data: Data) -> Lyrics {
        let delegate = TTMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else { return Lyrics(lines: []) }
        let sorted = delegate.resultLines.sorted { $0.time < $1.time }
        return Lyrics(lines: sorted)
    }

    public static func parse(_ text: String) -> Lyrics {
        parse(Data(text.utf8))
    }

    /// Accepts `mm:ss.mmm`, `hh:mm:ss.mmm`, `s`, `ms`, and plain seconds.
    static func parseTime(_ raw: String) -> TimeInterval? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        if value.hasSuffix("ms") {
            return Double(value.dropLast(2)).map { $0 / 1000 }
        }
        if value.hasSuffix("s") {
            return Double(value.dropLast())
        }

        let parts = value.split(separator: ":").map(String.init)
        switch parts.count {
        case 1:
            return Double(parts[0])
        case 2:
            guard let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { return nil }
            return minutes * 60 + seconds
        case 3:
            guard let hours = Double(parts[0]),
                  let minutes = Double(parts[1]),
                  let seconds = Double(parts[2]) else { return nil }
            return hours * 3600 + minutes * 60 + seconds
        default:
            return nil
        }
    }
}

private final class TTMLDelegate: NSObject, XMLParserDelegate {
    private final class ActiveLine {
        let begin: TimeInterval
        var mainParts: [String] = []
        var translationParts: [String] = []

        init(begin: TimeInterval) {
            self.begin = begin
        }
    }

    private var activeLine: ActiveLine?
    private var roleStack: [String?] = []
    private var insideParagraph = false
    var resultLines: [LyricLine] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = Self.localName(elementName)

        if name == "p" {
            insideParagraph = true
            roleStack = []
            if let begin = attributeDict["begin"].flatMap(TTMLParser.parseTime) {
                activeLine = ActiveLine(begin: begin)
            } else {
                activeLine = nil
            }
            return
        }

        if insideParagraph, name == "span" {
            // With namespace processing off the attribute key is usually
            // "ttm:role" (or simply "role" in hand-written files).
            let role = attributeDict.first { key, _ in
                Self.localName(key) == "role"
            }?.value
            roleStack.append(role)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideParagraph, let activeLine else { return }
        if roleStack.contains(where: { $0 == "x-bg" || $0 == "x-roman" || $0 == "x-romanization" }) {
            return
        }
        if roleStack.contains(where: { $0 == "x-translation" }) {
            activeLine.translationParts.append(string)
        } else {
            activeLine.mainParts.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = Self.localName(elementName)

        if name == "span", insideParagraph {
            if !roleStack.isEmpty { roleStack.removeLast() }
            return
        }

        if name == "p" {
            defer {
                activeLine = nil
                insideParagraph = false
                roleStack = []
            }
            guard let activeLine else { return }

            let mainText = Self.normalized(activeLine.mainParts.joined())
            guard !mainText.isEmpty else { return }
            let translation = Self.normalized(activeLine.translationParts.joined())
            var text = mainText
            if !translation.isEmpty, translation != mainText {
                text += "\n" + translation
            }
            resultLines.append(LyricLine(time: activeLine.begin, text: text))
        }
    }

    private static func localName(_ name: String) -> String {
        if let range = name.range(of: "}", options: .backwards) {
            return String(name[range.upperBound...])
        }
        if let range = name.range(of: ":", options: .backwards) {
            return String(name[range.upperBound...])
        }
        return name
    }

    private static func normalized(_ text: String) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        // TTML word-level sorting can leave spaces between Chinese characters
        // even though the displayed line should not have them
        // (e.g. "都 是勇敢的" → "都是勇敢的"). Keep spaces between Latin words.
        let characters = Array(collapsed)
        var result = ""
        for index in characters.indices {
            if characters[index] == " ",
               index > 0,
               index + 1 < characters.count,
               isCJK(characters[index - 1]),
               isCJK(characters[index + 1]) {
                continue
            }
            result.append(characters[index])
        }
        return result
    }

    private static func isCJK(_ character: Character) -> Bool {
        for scalar in character.unicodeScalars {
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF,
                 0x3040...0x30FF, 0x31F0...0x31FF, 0x20000...0x2FA1F:
                continue
            default:
                return false
            }
        }
        return true
    }
}
