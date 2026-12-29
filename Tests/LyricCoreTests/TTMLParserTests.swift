import Foundation
import Testing
@testable import LyricCore

@Suite struct TTMLParserTests {
    private let sample = """
    <?xml version="1.0" encoding="utf-8"?>
    <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal">
      <body>
        <p begin="00:01.000" end="00:03.000" itunes:key="L1"><span begin="00:01.000" end="00:01.500">Hello</span> <span begin="00:01.500" end="00:03.000">world</span><span ttm:role="x-translation">你好世界</span></p>
        <p begin="00:04.500" end="00:06.000"><span begin="00:04.500" end="00:05.000">Second</span><span ttm:role="x-bg" begin="00:05.000" end="00:06.000">(ooh)</span></p>
        <p begin="00:07.000" end="00:09.000"><span ttm:role="x-roman">romaji</span><span begin="00:07.000" end="00:09.000">第三句</span></p>
        <p begin="00:10.000" end="00:12.000"><span>都</span> <span>是</span><span>勇敢的</span></p>
      </body>
    </tt>
    """

    @Test func parsesLinesTranslationsAndSkipsBackgroundAndRomanization() {
        let lyrics = TTMLParser.parse(sample)

        #expect(lyrics.lines.count == 4)
        #expect(lyrics.lines[0].text == "Hello world\n你好世界")
        #expect(abs(lyrics.lines[0].time - 1.0) < 0.0001)
        #expect(lyrics.lines[1].text == "Second")
        #expect(lyrics.lines[2].text == "第三句")
        #expect(abs(lyrics.lines[2].time - 7.0) < 0.0001)
    }

    @Test func removesSpacesBetweenChineseCharactersButKeepsLatinSpaces() {
        let lyrics = TTMLParser.parse(sample)

        #expect(lyrics.lines[3].text == "都是勇敢的")
        #expect(lyrics.lines[0].text.hasPrefix("Hello world"))
    }

    @Test func parsesTTMLTimeFormats() {
        #expect(abs((TTMLParser.parseTime("00:29.231") ?? -1) - 29.231) < 0.0001)
        #expect(abs((TTMLParser.parseTime("1:02:03.5") ?? -1) - 3723.5) < 0.0001)
        #expect(abs((TTMLParser.parseTime("12.5s") ?? -1) - 12.5) < 0.0001)
        #expect(abs((TTMLParser.parseTime("250ms") ?? -1) - 0.25) < 0.0001)
        #expect(TTMLParser.parseTime("nonsense") == nil)
    }

    @Test func invalidXMLReturnsEmptyLyrics() {
        #expect(TTMLParser.parse("<tt><body><p").isEmpty)
    }
}
