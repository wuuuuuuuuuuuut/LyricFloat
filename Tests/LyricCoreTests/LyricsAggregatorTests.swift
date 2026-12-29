import Foundation
import Testing
@testable import LyricCore

private final class StubLyricsProvider: SyncedLyricsProvider, @unchecked Sendable {
    let source: LyricsSource
    private let result: Result<LyricsMatch?, Error>

    init(source: LyricsSource, result: Result<LyricsMatch?, Error>) {
        self.source = source
        self.result = result
    }

    func findSyncedLyrics(for query: TrackQuery) async throws -> LyricsMatch? {
        try result.get()
    }
}

@Suite struct LyricsAggregatorTests {
    private let query = TrackQuery(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 270)

    @Test func defaultOrderPutsNeteaseBeforeLRCLIB() {
        let aggregator = LyricsAggregator()

        #expect(aggregator.providers.map(\.source) == [.netease, .lrclib, .qqMusic])
    }

    @Test func firstMatchStopsTheChain() async throws {
        let match = LyricsMatch(rawLRC: "[00:01.00]One", recordID: 1, source: .lrclib)
        let aggregator = LyricsAggregator(providers: [
            StubLyricsProvider(source: .lrclib, result: .success(match)),
            StubLyricsProvider(source: .netease, result: .failure(LyricsProviderError("should not be called"))),
        ])

        let outcome = try await aggregator.findSyncedLyrics(for: query)

        #expect(outcome.match == match)
        #expect(outcome.attemptedSources == [.lrclib])
        #expect(outcome.failures.isEmpty)
    }

    @Test func fallsThroughNilToNextProvider() async throws {
        let match = LyricsMatch(rawLRC: "[00:01.00]Two", recordID: 2, source: .netease)
        let aggregator = LyricsAggregator(providers: [
            StubLyricsProvider(source: .lrclib, result: .success(nil)),
            StubLyricsProvider(source: .netease, result: .success(match)),
            StubLyricsProvider(source: .qqMusic, result: .success(nil)),
        ])

        let outcome = try await aggregator.findSyncedLyrics(for: query)

        #expect(outcome.match == match)
        #expect(outcome.attemptedSources == [.lrclib, .netease])
        #expect(outcome.failures.isEmpty)
    }

    @Test func recordsFailuresAndContinues() async throws {
        let aggregator = LyricsAggregator(providers: [
            StubLyricsProvider(source: .lrclib, result: .failure(LyricsProviderError("限流"))),
            StubLyricsProvider(source: .netease, result: .success(nil)),
            StubLyricsProvider(source: .qqMusic, result: .failure(LyricsProviderError("HTTP 500"))),
        ])

        let outcome = try await aggregator.findSyncedLyrics(for: query)

        #expect(outcome.match == nil)
        #expect(outcome.attemptedSources == [.lrclib, .netease, .qqMusic])
        #expect(outcome.failures.map(\.source) == [.lrclib, .qqMusic])
        #expect(outcome.failures.map(\.reason) == ["限流", "HTTP 500"])
    }

    @Test func recordsSourceOfReturnedMatchFromAnotherSource() async throws {
        let match = LyricsMatch(rawLRC: "[00:01.00]AMLL", recordID: 186016, source: .amll)
        let aggregator = LyricsAggregator(providers: [
            StubLyricsProvider(source: .lrclib, result: .success(nil)),
            StubLyricsProvider(source: .netease, result: .success(match)),
        ])

        let outcome = try await aggregator.findSyncedLyrics(for: query)

        #expect(outcome.match?.source == .amll)
        #expect(outcome.attemptedSources == [.lrclib, .netease, .amll])
    }

    @Test func lyricsMatchSurvivesCacheRoundTrip() throws {
        let original = LyricsMatch(
            rawLRC: "[00:01.00]Hello\n[00:02.00]World",
            recordID: 186016,
            source: .netease
        )
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(LyricsMatch.self, from: encoded)

        #expect(decoded == original)
        #expect(decoded.source == .netease)
    }

    @Test func searchTermsUseCleanedTitleAsSecondAttempt() {
        let terms = NeteaseLyricsClient.searchTerms(
            for: TrackQuery(title: "晴天 (Live)", artist: "周杰伦")
        )

        #expect(terms == ["晴天 (Live) 周杰伦", "晴天 周杰伦"])

        let qqTerms = QQMusicLyricsClient.searchTerms(
            for: TrackQuery(title: "Hello - Remastered 2015", artist: "Adele")
        )
        #expect(qqTerms == ["Hello - Remastered 2015 Adele", "Hello Adele"])
    }

    @Test func qqBase64LyricsDecode() {
        let text = "[00:01.00]Hello"
        let encoded = Data(text.utf8).base64EncodedString()

        #expect(QQMusicLyricsClient.decodeBase64Text(encoded) == text)
        #expect(QQMusicLyricsClient.decodeBase64Text("not base64 at all") == "not base64 at all")
        #expect(QQMusicLyricsClient.decodeBase64Text("") == nil)
        #expect(QQMusicLyricsClient.decodeBase64Text(nil) == nil)
    }
}
