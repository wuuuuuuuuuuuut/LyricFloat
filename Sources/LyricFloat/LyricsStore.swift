import CryptoKit
import Foundation
import LyricCore

protocol LyricsProviding: Sendable {
    func lyrics(for query: TrackQuery, forceRefresh: Bool) async throws -> LyricsLookupOutcome
}

/// Aggregated lookup (LRCLIB → 网易云/AMLL → QQ 音乐) plus a small on-disk cache
/// in Application Support.
///
/// The actor serializes cache reads/writes; network awaits inside the actor
/// allow a newer track's lookup to proceed without waiting for an old one.
actor LyricsStore: LyricsProviding {
    private let aggregator: LyricsAggregator
    private let cacheDirectory: URL
    private var memory: [String: LyricsMatch] = [:]

    init(aggregator: LyricsAggregator = LyricsAggregator(), cacheDirectory: URL? = nil) {
        self.aggregator = aggregator
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = support
                .appendingPathComponent("LyricFloat", isDirectory: true)
                .appendingPathComponent("cache", isDirectory: true)
        }
    }

    func lyrics(for query: TrackQuery, forceRefresh: Bool) async throws -> LyricsLookupOutcome {
        let key = cacheKey(for: query)

        if !forceRefresh {
            if let cached = memory[key] {
                return cachedOutcome(cached)
            }
            if let cached = loadCached(key: key) {
                memory[key] = cached
                return cachedOutcome(cached)
            }
        }

        let outcome = try await aggregator.findSyncedLyrics(for: query)
        if let match = outcome.match {
            memory[key] = match
            save(match, key: key)
        }
        return outcome
    }

    private func cachedOutcome(_ match: LyricsMatch) -> LyricsLookupOutcome {
        LyricsLookupOutcome(
            match: match,
            attemptedSources: [match.source],
            failures: []
        )
    }

    private func cacheKey(for query: TrackQuery) -> String {
        // v2 (1.4): the source priority changed to NetEase first. Ignore cache
        // entries created while LRCLIB was first, otherwise Chinese songs that
        // already had traditional-Chinese LRCLIB lyrics would never re-match.
        let digest = SHA256.hash(data: Data(("v2\n" + query.cacheKey).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func loadCached(key: String) -> LyricsMatch? {
        let jsonURL = cacheDirectory.appendingPathComponent(key + ".json", isDirectory: false)
        if let data = try? Data(contentsOf: jsonURL),
           let cached = try? JSONDecoder().decode(LyricsMatch.self, from: data),
           !cached.lyrics.isEmpty {
            return cached
        }

        // v1 files were raw LRC with no source metadata. Treat them as LRCLIB.
        let legacyURL = cacheDirectory.appendingPathComponent(key + ".lrc", isDirectory: false)
        if let raw = try? String(contentsOf: legacyURL, encoding: .utf8) {
            let legacy = LyricsMatch(rawLRC: raw)
            if !legacy.lyrics.isEmpty { return legacy }
        }
        return nil
    }

    private func save(_ match: LyricsMatch, key: String) {
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(match)
            let url = cacheDirectory.appendingPathComponent(key + ".json", isDirectory: false)
            try data.write(to: url, options: .atomic)
        } catch {
            // The cache is only a convenience; failing to write it must not break playback.
        }
    }
}
