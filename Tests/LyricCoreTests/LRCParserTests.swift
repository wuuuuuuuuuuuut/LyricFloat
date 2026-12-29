import Testing
@testable import LyricCore

@Suite struct LRCParserTests {
    @Test func parsesAndSortsTimestampedLines() {
        let lrc = """
        [ti:Demo]
        [ar:Artist]
        [00:12.34]second
        [00:03.5]first
        [00:20.00]
        [00:31.000]third
        """

        let lyrics = LRCParser.parse(lrc)

        #expect(lyrics.lines.map(\.text) == ["first", "second", "third"])
        #expect(abs(lyrics.lines[0].time - 3.5) < 0.0001)
        #expect(abs(lyrics.lines[1].time - 12.34) < 0.0001)
        #expect(abs(lyrics.lines[2].time - 31.0) < 0.0001)
    }

    @Test func multipleTimestampsOnOneLine() {
        let lyrics = LRCParser.parse("[00:10.00][00:20.00]Chorus\n[00:30.00]End")

        #expect(lyrics.lines.map(\.text) == ["Chorus", "Chorus", "End"])
        #expect(lyrics.lines.map(\.time) == [10, 20, 30])
    }

    @Test func sameTimestampLinesAreMergedIntoBilingualLine() {
        let lyrics = LRCParser.parse("[00:05.00]Hello\n[00:05.00]你好\n[00:09.00]World")

        #expect(lyrics.lines.count == 2)
        #expect(lyrics.lines[0].text == "Hello\n你好")
    }

    @Test func duplicateTextAtSameTimestampIsNotRepeated() {
        let lyrics = LRCParser.parse("[00:05.00]Hello\n[00:05.00]Hello")

        #expect(lyrics.lines.count == 1)
        #expect(lyrics.lines[0].text == "Hello")
    }

    @Test func positiveOffsetMovesLyricsEarlier() {
        let lyrics = LRCParser.parse("[offset:500]\n[00:10.00]Line")

        #expect(abs((lyrics.lines.first?.time ?? -1) - 9.5) < 0.0001)
    }

    @Test func negativeOffsetMovesLyricsLater() {
        let lyrics = LRCParser.parse("[offset:-500]\n[00:10.00]Line")

        #expect(abs((lyrics.lines.first?.time ?? -1) - 10.5) < 0.0001)
    }

    @Test func fractionalFormatsAndShortMinutes() {
        let lyrics = LRCParser.parse("[00:01.234]A\n[00:02:50]B\n[00:03]C\n[1:02.50]D")

        #expect(lyrics.lines.map(\.time) == [1.234, 2.5, 3, 62.5])
    }

    @Test func bomCRLFAndEnhancedWordTimestamps() {
        let lrc = "\u{FEFF}[00:01.00]<00:01.00>Hello <00:01.50>world\r\n[00:02.00]Second\r\n"

        let lyrics = LRCParser.parse(lrc)

        #expect(lyrics.lines.map(\.text) == ["Hello world", "Second"])
    }

    @Test func metadataAndPlainTextAreIgnored() {
        #expect(LRCParser.parse("[ti:Title]\n[ar:Artist]\n[al:Album]").isEmpty)
        #expect(LRCParser.parse("just plain lyrics\nwithout timestamps").isEmpty)
        #expect(LRCParser.parse("").isEmpty)
    }

    @Test func indexLookupAndNeighbors() {
        let lyrics = Lyrics(lines: [
            LyricLine(time: 1, text: "a"),
            LyricLine(time: 5, text: "b"),
            LyricLine(time: 10, text: "c"),
        ])

        #expect(lyrics.index(at: 0.99) == nil)
        #expect(lyrics.index(at: 1) == 0)
        #expect(lyrics.index(at: 4.99) == 0)
        #expect(lyrics.index(at: 5) == 1)
        #expect(lyrics.index(at: 10) == 2)
        #expect(lyrics.index(at: 99) == 2)

        let beforeFirst = lyrics.neighbors(at: 0.5)
        #expect(beforeFirst.previous == nil)
        #expect(beforeFirst.current == nil)
        #expect(beforeFirst.next?.text == "a")

        let middle = lyrics.neighbors(at: 6)
        #expect(middle.previous?.text == "a")
        #expect(middle.current?.text == "b")
        #expect(middle.next?.text == "c")

        let afterLast = lyrics.neighbors(at: 99)
        #expect(afterLast.previous?.text == "b")
        #expect(afterLast.current?.text == "c")
        #expect(afterLast.next == nil)
    }
}
