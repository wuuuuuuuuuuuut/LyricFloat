import Testing
@testable import LyricCore

@Suite struct LyricsTranslationTests {
    @Test func mergesSameTimestampTranslation() {
        let main = LRCParser.parse("[00:05.00]Hello\n[00:09.00]World")
        let translation = LRCParser.parse("[00:05.00]你好\n[00:09.00]世界")

        let merged = main.merging(translation: translation)

        #expect(merged.lines.map(\.text) == ["Hello\n你好", "World\n世界"])
        #expect(merged.lines.map(\.time) == [5, 9])
    }

    @Test func toleratesSmallTimingDifference() {
        let main = LRCParser.parse("[00:05.00]Hello")
        let translation = LRCParser.parse("[00:05.30]你好")

        #expect(main.merging(translation: translation).lines[0].text == "Hello\n你好")
    }

    @Test func attachesTranslationToNearestLine() {
        let main = LRCParser.parse("[00:05.00]Five\n[00:09.00]Nine")
        let translation = LRCParser.parse("[00:05.20]五\n[00:08.70]九")

        let merged = main.merging(translation: translation)

        #expect(merged.lines[0].text == "Five\n五")
        #expect(merged.lines[1].text == "Nine\n九")
    }

    @Test func skipsPlaceholderAndUnmatchedTranslations() {
        let main = LRCParser.parse("[00:05.00]Hello\n[00:09.00]World")
        let translation = LRCParser.parse("[00:05.00]//\n[00:05.10]...\n[00:07.00]孤立\n[00:09.00]世界")

        let merged = main.merging(translation: translation)

        #expect(merged.lines[0].text == "Hello")
        #expect(merged.lines[1].text == "World\n世界")
    }

    @Test func doesNotDuplicateExistingTranslation() {
        let main = LRCParser.parse("[00:05.00]Hello\n[00:05.00]你好")
        let translation = LRCParser.parse("[00:05.00]你好")

        #expect(main.merging(translation: translation).lines[0].text == "Hello\n你好")
    }

    @Test func emptyTranslationLeavesLyricsUnchanged() {
        let main = LRCParser.parse("[00:05.00]Hello")

        #expect(main.merging(translation: Lyrics(lines: [])) == main)
    }
}
