import Foundation

/// A source of time-synced lyrics for one track query.
public protocol SyncedLyricsProvider {
    var source: LyricsSource { get }
    func findSyncedLyrics(for query: TrackQuery) async throws -> LyricsMatch?
}

public struct LyricsProviderFailure: Equatable, Sendable {
    public let source: LyricsSource
    public let reason: String

    public init(source: LyricsSource, reason: String) {
        self.source = source
        self.reason = reason
    }
}

public struct LyricsLookupOutcome: Equatable, Sendable {
    public let match: LyricsMatch?
    public let attemptedSources: [LyricsSource]
    public let failures: [LyricsProviderFailure]

    public init(
        match: LyricsMatch?,
        attemptedSources: [LyricsSource],
        failures: [LyricsProviderFailure]
    ) {
        self.match = match
        self.attemptedSources = attemptedSources
        self.failures = failures
    }
}

/// Tries the sources in the user-chosen order and falls back only when a
/// source has no match or is temporarily unavailable:
///
///     网易云音乐（能用 AMLL 开源歌词库时优先用 AMLL）→ LRCLIB → QQ 音乐
///
/// NetEase is first because Chinese lyrics there are usually simplified
/// Chinese (LRCLIB uploads are often traditional Chinese).
///
/// A provider returning `nil` means "no match"; throwing means "temporarily
/// unavailable" and is recorded without stopping the chain.
public final class LyricsAggregator: @unchecked Sendable {
    public let providers: [any SyncedLyricsProvider]

    public init(providers: [any SyncedLyricsProvider]? = nil) {
        self.providers = providers ?? [
            NeteaseLyricsClient(),
            LRCLIBClient(),
            QQMusicLyricsClient(),
        ]
    }

    public func findSyncedLyrics(for query: TrackQuery) async throws -> LyricsLookupOutcome {
        var attempted: [LyricsSource] = []
        var failures: [LyricsProviderFailure] = []

        for provider in providers {
            try Task.checkCancellation()
            attempted.append(provider.source)

            do {
                if let match = try await provider.findSyncedLyrics(for: query) {
                    var sources = attempted
                    // A provider may return a match from another source (e.g.
                    // NetEase's search gives us an ID for an AMLL lyrics file).
                    if !sources.contains(match.source) {
                        sources.append(match.source)
                    }
                    return LyricsLookupOutcome(
                        match: match,
                        attemptedSources: sources,
                        failures: failures
                    )
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                failures.append(LyricsProviderFailure(
                    source: provider.source,
                    reason: error.localizedDescription
                ))
            }
        }

        return LyricsLookupOutcome(
            match: nil,
            attemptedSources: attempted,
            failures: failures
        )
    }
}
