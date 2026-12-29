import Foundation

/// NetEase Cloud Music (网易云音乐) fallback provider.
///
/// Uses the public web endpoints that power music.163.com: no login, no API key.
/// They are not a formally documented API, so every failure is treated as
/// non-fatal and the aggregator simply moves on to the next source.
///
/// When a NetEase candidate is found we first check the open AMLL TTML DB for
/// that `ncm-lyrics` ID (word-level source, rendered line-by-line here). If
/// AMLL doesn't have the track we use NetEase's own LRC + translation.
public final class NeteaseLyricsClient: SyncedLyricsProvider, @unchecked Sendable {
    public let source: LyricsSource = .netease

    public static let defaultBaseURL = URL(string: "https://music.163.com")!
    public static let defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36"

    private let baseURL: URL
    private let session: URLSession
    private let userAgent: String
    private let amll: AMLLLyricsClient

    public init(
        baseURL: URL = NeteaseLyricsClient.defaultBaseURL,
        session: URLSession = .shared,
        userAgent: String = NeteaseLyricsClient.defaultUserAgent,
        amllClient: AMLLLyricsClient = AMLLLyricsClient()
    ) {
        self.baseURL = baseURL
        self.session = session
        self.userAgent = userAgent
        self.amll = amllClient
    }

    public func findSyncedLyrics(for query: TrackQuery) async throws -> LyricsMatch? {
        guard !query.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        var triedIDs = Set<Int>()
        for (index, term) in Self.searchTerms(for: query).enumerated() {
            if index > 0 {
                try await Task.sleep(nanoseconds: 200_000_000)
            }
            if Task.isCancelled { return nil }

            let songs = try await search(term: term)
            let ranked = Self.rankedCandidates(from: songs, for: query)

            for candidate in ranked.prefix(3) where !triedIDs.contains(candidate.id) {
                triedIDs.insert(candidate.id)

                if let amllMatch = await amll.lyrics(forNeteaseID: candidate.id) {
                    return amllMatch
                }
                if Task.isCancelled { return nil }

                if let match = try await lyrics(for: candidate.id) {
                    return match
                }
            }
        }
        return nil
    }

    // MARK: - Search

    static func searchTerms(for query: TrackQuery) -> [String] {
        let artist = query.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = query.title.trimmingCharacters(in: .whitespacesAndNewlines)
        func combined(_ title: String) -> String {
            [title, artist].filter { !$0.isEmpty }.joined(separator: " ")
        }

        var terms = [combined(title)]
        let cleaned = LRCLIBClient.cleanedTitle(title)
        if !cleaned.isEmpty, cleaned != title {
            let alternative = combined(cleaned)
            if !terms.contains(alternative) { terms.append(alternative) }
        }
        return terms.filter { !$0.isEmpty }
    }

    private func search(term: String) async throws -> [NeteaseSong] {
        let data = try await request(
            path: "api/cloudsearch/pc",
            queryItems: [
                URLQueryItem(name: "s", value: term),
                URLQueryItem(name: "type", value: "1"),
                URLQueryItem(name: "offset", value: "0"),
                URLQueryItem(name: "limit", value: "20"),
            ]
        )

        let envelope: SearchEnvelope
        do {
            envelope = try JSONDecoder().decode(SearchEnvelope.self, from: data)
        } catch {
            throw LyricsProviderError("网易云音乐搜索返回了无法识别的内容")
        }
        if let code = envelope.code, code != 200 {
            throw LyricsProviderError("网易云音乐搜索失败（\(code)）")
        }
        return envelope.result?.songs ?? []
    }

    private struct RankedCandidate {
        let id: Int
        let title: String
        let artist: String
        let album: String
        let duration: TimeInterval?
        let score: Int
    }

    private static func rankedCandidates(from songs: [NeteaseSong], for query: TrackQuery) -> [RankedCandidate] {
        songs.enumerated().compactMap { index, song -> (Int, RankedCandidate)? in
            guard let id = song.id, let title = song.name, !title.isEmpty else { return nil }
            let artist = song.resolvedArtist
            let album = song.resolvedAlbum
            let duration = song.resolvedDuration

            guard let score = LRCLIBClient.candidateScore(
                title: title,
                artist: artist,
                album: album,
                duration: duration,
                for: query
            ) else {
                return nil
            }
            return (index, RankedCandidate(
                id: id,
                title: title,
                artist: artist,
                album: album,
                duration: duration,
                score: score
            ))
        }
        .sorted { lhs, rhs in
            if lhs.1.score != rhs.1.score { return lhs.1.score > rhs.1.score }
            return lhs.0 < rhs.0
        }
        .map { $0.1 }
    }

    // MARK: - Lyrics

    private func lyrics(for id: Int) async throws -> LyricsMatch? {
        let data = try await request(
            path: "api/song/lyric",
            queryItems: [
                URLQueryItem(name: "id", value: String(id)),
                URLQueryItem(name: "lv", value: "-1"),
                URLQueryItem(name: "kv", value: "-1"),
                URLQueryItem(name: "tv", value: "-1"),
                URLQueryItem(name: "rv", value: "-1"),
            ]
        )

        let response: LyricResponse
        do {
            response = try JSONDecoder().decode(LyricResponse.self, from: data)
        } catch {
            throw LyricsProviderError("网易云音乐歌词返回了无法识别的内容")
        }
        if let code = response.code, code != 200 {
            throw LyricsProviderError("网易云音乐歌词请求失败（\(code)）")
        }
        if response.nolyric == true || response.uncollected == true {
            return nil
        }

        guard let rawOriginal = response.lrc?.lyric,
              !rawOriginal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let original = LRCParser.parse(rawOriginal)
        guard !original.isEmpty else { return nil }

        let translation = LRCParser.parse(response.tlyric?.lyric ?? "")
        let merged = original.merging(translation: translation)

        return LyricsMatch(
            lyrics: merged,
            rawLRC: rawOriginal,
            recordID: id,
            source: .netease
        )
    }

    // MARK: - HTTP + response shapes

    private func request(path: String, queryItems: [URLQueryItem]) async throws -> Data {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw LyricsProviderError("网易云音乐地址无效")
        }
        var basePath = components.path
        while basePath.hasSuffix("/") { basePath.removeLast() }
        components.path = basePath + "/" + path
        components.queryItems = queryItems
        guard let url = components.url else { throw LyricsProviderError("网易云音乐地址无效") }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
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
            throw LyricsProviderError("网络错误：\(error.localizedDescription)")
        } catch {
            throw LyricsProviderError("网络错误：\(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw LyricsProviderError("网易云音乐返回了无法识别的响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw LyricsProviderError("网易云音乐暂时不可用（HTTP \(http.statusCode)）")
        }
        return data
    }

    private struct SearchEnvelope: Decodable {
        let code: Int?
        let result: SearchResult?
    }

    private struct SearchResult: Decodable {
        let songs: [NeteaseSong]?
    }

    private struct NeteaseArtist: Decodable {
        let name: String?
    }

    private struct NeteaseAlbum: Decodable {
        let name: String?
    }

    private struct NeteaseSong: Decodable {
        let id: Int?
        let name: String?
        let artists: [NeteaseArtist]?
        let ar: [NeteaseArtist]?
        let album: NeteaseAlbum?
        let al: NeteaseAlbum?
        let duration: Double?
        let dt: Double?

        var resolvedArtist: String {
            (artists ?? ar ?? []).compactMap(\.name).filter { !$0.isEmpty }.joined(separator: " / ")
        }

        var resolvedAlbum: String {
            (album ?? al)?.name ?? ""
        }

        var resolvedDuration: TimeInterval? {
            guard let milliseconds = dt ?? duration else { return nil }
            return milliseconds / 1000.0
        }
    }

    private struct LyricText: Decodable {
        let lyric: String?
    }

    private struct LyricResponse: Decodable {
        let code: Int?
        let lrc: LyricText?
        let tlyric: LyricText?
        let nolyric: Bool?
        let uncollected: Bool?
    }
}
