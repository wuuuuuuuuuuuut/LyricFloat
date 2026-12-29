import Foundation

/// The small piece of information we get from the currently playing track.
public struct TrackQuery: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval

    public init(title: String, artist: String = "", album: String = "", duration: TimeInterval = 0) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }

    public var cacheKey: String {
        [title, artist, album, String(Int(duration.rounded()))].joined(separator: "\u{1F}")
    }
}

public struct LyricsMatch: Codable, Equatable, Sendable {
    public let lyrics: Lyrics
    public let rawLRC: String
    public let recordID: Int?
    public let source: LyricsSource

    public init(
        lyrics: Lyrics,
        rawLRC: String,
        recordID: Int? = nil,
        source: LyricsSource = .lrclib
    ) {
        self.lyrics = lyrics
        self.rawLRC = rawLRC
        self.recordID = recordID
        self.source = source
    }

    public init(rawLRC: String, recordID: Int? = nil, source: LyricsSource = .lrclib) {
        self.rawLRC = rawLRC
        self.lyrics = LRCParser.parse(rawLRC)
        self.recordID = recordID
        self.source = source
    }
}

/// A record from the LRCLIB v1 API. Fields are optional because records can
/// contain only plain lyrics, only synced lyrics, or be instrumental.
public struct LyricsRecord: Decodable, Equatable, Sendable {
    public let id: Int?
    public let trackName: String?
    public let artistName: String?
    public let albumName: String?
    public let duration: Double?
    public let instrumental: Bool?
    public let hasWordSync: Bool?
    public let plainLyrics: String?
    public let syncedLyrics: String?

    public init(
        id: Int? = nil,
        trackName: String? = nil,
        artistName: String? = nil,
        albumName: String? = nil,
        duration: Double? = nil,
        instrumental: Bool? = nil,
        hasWordSync: Bool? = nil,
        plainLyrics: String? = nil,
        syncedLyrics: String? = nil
    ) {
        self.id = id
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = albumName
        self.duration = duration
        self.instrumental = instrumental
        self.hasWordSync = hasWordSync
        self.plainLyrics = plainLyrics
        self.syncedLyrics = syncedLyrics
    }
}

public enum LRCLIBError: Error, LocalizedError, Equatable, Sendable {
    case notFound
    case rateLimited(retryAfter: TimeInterval?)
    case server(Int)
    case invalidResponse
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .notFound:
            return "没有找到这首歌的同步歌词"
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "歌词服务限流，约 \(Int(ceil(retryAfter))) 秒后可重试"
            }
            return "歌词服务限流，请稍后再试"
        case .server(let status):
            return "歌词服务暂时不可用（HTTP \(status)）"
        case .invalidResponse:
            return "歌词服务返回了无法识别的内容"
        case .transport(let message):
            return "网络错误：\(message)"
        }
    }
}

/// A tiny client for LRCLIB (https://lrclib.net) — a free, key-less lyrics database.
///
/// Search strategy:
/// 1. Try `/api/get` with the exact signature (title, artist, album, duration).
/// 2. If that fails, try `/api/search`; rank the results locally.
public final class LRCLIBClient: SyncedLyricsProvider, @unchecked Sendable {
    public static let defaultBaseURL = URL(string: "https://lrclib.net")!
    public static let defaultUserAgent = "LyricFloat/1.4 (macOS desktop lyrics prototype)"

    public var source: LyricsSource { .lrclib }

    private let baseURL: URL
    private let session: URLSession
    private let userAgent: String

    public init(
        baseURL: URL = LRCLIBClient.defaultBaseURL,
        session: URLSession = .shared,
        userAgent: String = LRCLIBClient.defaultUserAgent
    ) {
        self.baseURL = baseURL
        self.session = session
        self.userAgent = userAgent
    }

    public func findSyncedLyrics(for query: TrackQuery) async throws -> LyricsMatch? {
        let title = query.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let normalizedQuery = TrackQuery(
            title: title,
            artist: query.artist.trimmingCharacters(in: .whitespacesAndNewlines),
            album: query.album.trimmingCharacters(in: .whitespacesAndNewlines),
            duration: query.duration
        )

        if !normalizedQuery.artist.isEmpty {
            do {
                let record: LyricsRecord = try await fetch(
                    path: "api/get",
                    queryItems: Self.signatureItems(for: normalizedQuery)
                )
                if let match = Self.makeMatch(from: record) {
                    return match
                }
            } catch LRCLIBError.notFound {
                // Fall through to the looser search.
            }
        }

        return try await searchSyncedLyrics(for: normalizedQuery)
    }

    // MARK: - Requests

    private func searchSyncedLyrics(for query: TrackQuery) async throws -> LyricsMatch? {
        var attempts: [[URLQueryItem]] = []
        attempts.append(Self.titleAndArtistItems(title: query.title, artist: query.artist))

        let cleaned = Self.cleanedTitle(query.title)
        if !cleaned.isEmpty, cleaned != query.title {
            attempts.append(Self.titleAndArtistItems(title: cleaned, artist: query.artist))
        }

        let keyword = [query.title, query.artist]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if !keyword.isEmpty {
            attempts.append([URLQueryItem(name: "q", value: keyword)])
        }

        for (index, items) in attempts.enumerated() {
            if index > 0 {
                // LRCLIB asks clients to leave a short pause between requests.
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            if Task.isCancelled { return nil }

            let records: [LyricsRecord] = try await fetch(path: "api/search", queryItems: items)

            struct ScoredCandidate {
                let record: LyricsRecord
                let score: Int
                let durationDifference: Double
            }

            var candidates: [ScoredCandidate] = []
            for record in records {
                guard let score = Self.candidateScore(record, for: query),
                      let raw = record.syncedLyrics,
                      !LRCParser.parse(raw).isEmpty else {
                    continue
                }
                let candidateDuration = record.duration ?? query.duration
                candidates.append(ScoredCandidate(
                    record: record,
                    score: score,
                    durationDifference: abs(candidateDuration - query.duration)
                ))
            }

            candidates.sort { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.durationDifference < rhs.durationDifference
            }

            if let best = candidates.first, let match = Self.makeMatch(from: best.record) {
                return match
            }
        }

        return nil
    }

    private func fetch<T: Decodable>(path: String, queryItems: [URLQueryItem]) async throws -> T {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw LRCLIBError.invalidResponse
        }
        var basePath = components.path
        while basePath.hasSuffix("/") { basePath.removeLast() }
        components.path = basePath + "/" + path
        components.queryItems = queryItems
        guard let url = components.url else { throw LRCLIBError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw LRCLIBError.transport(error.localizedDescription)
        } catch {
            throw LRCLIBError.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw LRCLIBError.invalidResponse
        }

        switch http.statusCode {
        case 200..<300:
            break
        case 404:
            throw LRCLIBError.notFound
        case 429:
            let retryAfterText = http.value(forHTTPHeaderField: "Retry-After")?
                .trimmingCharacters(in: .whitespaces)
            let retryAfter = retryAfterText.flatMap { TimeInterval($0) }
            throw LRCLIBError.rateLimited(retryAfter: retryAfter)
        default:
            throw LRCLIBError.server(http.statusCode)
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw LRCLIBError.invalidResponse
        }
    }

    // MARK: - Pure matching helpers (unit-tested)

    static func titleAndArtistItems(title: String, artist: String) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artist))
        }
        return items
    }

    static func signatureItems(for query: TrackQuery) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "track_name", value: query.title),
            URLQueryItem(name: "artist_name", value: query.artist),
        ]
        if !query.album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: query.album))
        }
        if query.duration.isFinite, query.duration >= 1, query.duration <= 3600 {
            items.append(URLQueryItem(name: "duration", value: String(Int(query.duration.rounded()))))
        }
        return items
    }

    static func makeMatch(from record: LyricsRecord) -> LyricsMatch? {
        guard let raw = record.syncedLyrics,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let lyrics = LRCParser.parse(raw)
        guard !lyrics.isEmpty else { return nil }
        return LyricsMatch(lyrics: lyrics, rawLRC: raw, recordID: record.id)
    }

    /// Loose text form used only for comparing titles and artists: case folded,
    /// punctuation and spacing removed.
    static func compact(_ text: String) -> String {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: nil
        )
        let normalized = folded
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
        return String(normalized.filter { $0.isLetter || $0.isNumber })
    }

    /// Remove common edition markers such as "(Live)" or "- Remastered 2015"
    /// for a second, more forgiving search attempt.
    static func cleanedTitle(_ title: String) -> String {
        var text = title
        let ns = text as NSString
        let bracketPattern = try! NSRegularExpression(
            pattern: #"\s*[\(（\[【].*?[\)）\]】]\s*"#
        )
        text = bracketPattern.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: ns.length),
            withTemplate: " "
        )
        let suffixPattern = try! NSRegularExpression(pattern: #"\s+-\s+.*$"#)
        text = suffixPattern.stringByReplacingMatches(
            in: text,
            range: NSRange(location: 0, length: (text as NSString).length),
            withTemplate: ""
        )
        return text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Returns nil if this candidate is clearly not the same song.
    static func candidateScore(_ record: LyricsRecord, for query: TrackQuery) -> Int? {
        guard let synced = record.syncedLyrics,
              !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              record.instrumental != true else {
            return nil
        }
        return candidateScore(
            title: record.trackName ?? "",
            artist: record.artistName ?? "",
            album: record.albumName ?? "",
            duration: record.duration,
            for: query
        )
    }

    /// The metadata-only half of the matcher, shared by the other providers.
    static func candidateScore(
        title: String,
        artist: String,
        album: String,
        duration: Double?,
        for query: TrackQuery
    ) -> Int? {
        let queryTitle = compact(query.title)
        let recordTitle = compact(title)
        guard !queryTitle.isEmpty, !recordTitle.isEmpty else { return nil }

        var score: Int
        if recordTitle == queryTitle {
            score = 60
        } else if recordTitle.contains(queryTitle) || queryTitle.contains(recordTitle) {
            score = 30
        } else {
            return nil
        }

        let queryArtist = compact(query.artist)
        if !queryArtist.isEmpty {
            let recordArtist = compact(artist)
            if recordArtist == queryArtist {
                score += 40
            } else if recordArtist.contains(queryArtist) || queryArtist.contains(recordArtist) {
                score += 20
            } else {
                return nil
            }
        }

        let queryAlbum = compact(query.album)
        if !queryAlbum.isEmpty {
            let recordAlbum = compact(album)
            if recordAlbum == queryAlbum {
                score += 8
            } else if !recordAlbum.isEmpty,
                      recordAlbum.contains(queryAlbum) || queryAlbum.contains(recordAlbum) {
                score += 4
            }
        }

        if let duration, query.duration > 0 {
            let difference = abs(duration - query.duration)
            if difference > 10 { return nil }
            if difference < 1.5 {
                score += 30
            } else if difference < 3 {
                score += 20
            } else if difference < 6 {
                score += 8
            } else {
                score -= 5
            }
        }

        let queryMentionsLive = queryTitle.contains("live")
            || queryTitle.contains("现场")
            || queryTitle.contains("演唱会")
        let recordMentionsLive = recordTitle.contains("live")
            || recordTitle.contains("现场")
            || recordTitle.contains("演唱会")
        if recordMentionsLive && !queryMentionsLive {
            score -= 25
        }

        return score
    }
}
