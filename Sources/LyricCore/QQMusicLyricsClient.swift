import Foundation

/// QQ Music (QQ 音乐) fallback provider.
///
/// Anonymous, no login and no API key:
/// - `smartbox_new.fcg` for title/artist search (the regular search CGI is
///   heavily risk-controlled and returns empty results for anonymous clients),
/// - `fcg_play_single_song.fcg` for album + duration,
/// - `musicu.fcg` → `GetPlayLyricInfo` for the LRC, requested in plain base64
///   mode (`qrc=0, crypt=0`), so no QRC decryption is needed.
///
/// These are web endpoints rather than a published API. All failures are
/// non-fatal and handled by the aggregator.
public final class QQMusicLyricsClient: SyncedLyricsProvider, @unchecked Sendable {
    public let source: LyricsSource = .qqMusic

    private let session: URLSession
    private let searchBaseURL: URL
    private let musicuURL: URL
    private let userAgent: String

    public init(
        session: URLSession = .shared,
        searchBaseURL: URL = URL(string: "https://c.y.qq.com")!,
        musicuURL: URL = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!,
        userAgent: String = "okhttp/3.14.9"
    ) {
        self.session = session
        self.searchBaseURL = searchBaseURL
        self.musicuURL = musicuURL
        self.userAgent = userAgent
    }

    public func findSyncedLyrics(for query: TrackQuery) async throws -> LyricsMatch? {
        guard !query.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        var triedMIDs = Set<String>()
        for (index, term) in Self.searchTerms(for: query).enumerated() {
            if index > 0 {
                try await Task.sleep(nanoseconds: 200_000_000)
            }
            if Task.isCancelled { return nil }

            let items = try await search(term: term)
            let ranked = items.compactMap { item -> (item: QQSearchItem, score: Int)? in
                guard let name = item.name, let singer = item.singer else { return nil }
                guard let score = LRCLIBClient.candidateScore(
                    title: name,
                    artist: singer,
                    album: "",
                    duration: nil,
                    for: query
                ) else { return nil }
                return (item, score)
            }
            .sorted { $0.score > $1.score }

            for (item, _) in ranked.prefix(3) {
                guard let mid = item.mid, !mid.isEmpty, !triedMIDs.contains(mid) else { continue }
                triedMIDs.insert(mid)
                if Task.isCancelled { return nil }

                guard let detail = try await detail(mid: mid) else { continue }
                guard let score = LRCLIBClient.candidateScore(
                    title: detail.name ?? "",
                    artist: detail.artistNames,
                    album: detail.albumName,
                    duration: detail.duration,
                    for: query
                ), score > 0 else {
                    continue
                }

                if let match = try await lyrics(mid: mid) {
                    return match
                }
            }
        }
        return nil
    }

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

    // MARK: - Search / detail

    private func search(term: String) async throws -> [QQSearchItem] {
        let url = try makeURL(
            base: searchBaseURL,
            path: "splcloud/fcgi-bin/smartbox_new.fcg",
            queryItems: [
                URLQueryItem(name: "key", value: term),
                URLQueryItem(name: "format", value: "json"),
                URLQueryItem(name: "inCharset", value: "utf8"),
                URLQueryItem(name: "outCharset", value: "utf-8"),
            ]
        )
        let data = try await send(makeGET(url))
        let envelope: SmartboxEnvelope
        do {
            envelope = try JSONDecoder().decode(SmartboxEnvelope.self, from: data)
        } catch {
            throw LyricsProviderError("QQ 音乐搜索返回了无法识别的内容")
        }
        if let code = envelope.code, code != 0 {
            throw LyricsProviderError("QQ 音乐搜索失败（\(code)）")
        }
        return envelope.data?.song?.itemlist ?? []
    }

    private func detail(mid: String) async throws -> QQDetailSong? {
        let url = try makeURL(
            base: searchBaseURL,
            path: "v8/fcg-bin/fcg_play_single_song.fcg",
            queryItems: [
                URLQueryItem(name: "format", value: "json"),
                URLQueryItem(name: "songmid", value: mid),
                URLQueryItem(name: "tpl", value: "yqq_song_detail"),
            ]
        )
        let data = try await send(makeGET(url))
        let envelope: QQDetailEnvelope
        do {
            envelope = try JSONDecoder().decode(QQDetailEnvelope.self, from: data)
        } catch {
            throw LyricsProviderError("QQ 音乐歌曲信息返回了无法识别的内容")
        }
        if let code = envelope.code, code != 0 {
            throw LyricsProviderError("QQ 音乐歌曲信息请求失败（\(code)）")
        }
        return envelope.data?.first
    }

    // MARK: - Lyrics

    private func lyrics(mid: String) async throws -> LyricsMatch? {
        let comm: [String: Any] = ["ct": 24, "cv": 0, "uin": "0"]
        let param: [String: Any] = [
            "songMid": mid,
            "qrc": 0,
            "crypt": 0,
            "trans": 1,
            "roma": 0,
        ]
        let req: [String: Any] = [
            "module": "music.musichallSong.PlayLyricInfo",
            "method": "GetPlayLyricInfo",
            "param": param,
        ]
        let payload: [String: Any] = ["comm": comm, "req": req]

        let body: Data
        do {
            body = try JSONSerialization.data(withJSONObject: payload)
        } catch {
            throw LyricsProviderError("QQ 音乐请求构造失败")
        }

        var request = URLRequest(url: musicuURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")

        let data = try await send(request)
        let envelope: MusicuEnvelope
        do {
            envelope = try JSONDecoder().decode(MusicuEnvelope.self, from: data)
        } catch {
            throw LyricsProviderError("QQ 音乐歌词返回了无法识别的内容")
        }
        if let code = envelope.code, code != 0 {
            throw LyricsProviderError("QQ 音乐歌词请求失败（\(code)）")
        }
        if let code = envelope.req?.code, code != 0 {
            throw LyricsProviderError("QQ 音乐歌词请求失败（\(code)）")
        }
        guard let payloadData = envelope.req?.data else { return nil }
        guard let rawOriginal = Self.decodeBase64Text(payloadData.lyric),
              !rawOriginal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let original = LRCParser.parse(rawOriginal)
        guard !original.isEmpty else { return nil }

        let translationRaw = Self.decodeBase64Text(payloadData.trans) ?? ""
        let translation = LRCParser.parse(translationRaw)
        let merged = original.merging(translation: translation)

        return LyricsMatch(
            lyrics: merged,
            rawLRC: rawOriginal,
            recordID: nil,
            source: .qqMusic
        )
    }

    static func decodeBase64Text(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        if let data = Data(base64Encoded: value, options: [.ignoreUnknownCharacters]),
           let text = String(data: data, encoding: .utf8),
           !text.isEmpty {
            return text
        }
        // Defensive: if the endpoint ever returns unencoded LRC, accept it too.
        return value
    }

    // MARK: - HTTP helpers

    private func makeURL(base: URL, path: String, queryItems: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw LyricsProviderError("QQ 音乐地址无效")
        }
        var basePath = components.path
        while basePath.hasSuffix("/") { basePath.removeLast() }
        components.path = basePath + "/" + path
        components.queryItems = queryItems
        guard let url = components.url else { throw LyricsProviderError("QQ 音乐地址无效") }
        return url
    }

    private func makeGET(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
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
            throw LyricsProviderError("QQ 音乐返回了无法识别的响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw LyricsProviderError("QQ 音乐暂时不可用（HTTP \(http.statusCode)）")
        }
        return data
    }

    // MARK: - Response shapes

    private struct SmartboxEnvelope: Decodable {
        let code: Int?
        let data: SmartboxData?
    }

    private struct SmartboxData: Decodable {
        let song: SmartboxSong?
    }

    private struct SmartboxSong: Decodable {
        let itemlist: [QQSearchItem]?
    }

    private struct QQSearchItem: Decodable {
        let name: String?
        let mid: String?
        let singer: String?
    }

    private struct QQDetailEnvelope: Decodable {
        let code: Int?
        let data: [QQDetailSong]?
    }

    private struct QQDetailSong: Decodable {
        let name: String?
        let mid: String?
        let interval: Double?
        let singer: [QQSinger]?
        let album: QQAlbum?

        var artistNames: String {
            (singer ?? []).compactMap(\.name).filter { !$0.isEmpty }.joined(separator: " / ")
        }

        var albumName: String {
            album?.name ?? ""
        }

        var duration: TimeInterval? {
            interval
        }
    }

    private struct QQSinger: Decodable {
        let name: String?
    }

    private struct QQAlbum: Decodable {
        let name: String?
    }

    private struct MusicuEnvelope: Decodable {
        let code: Int?
        let req: MusicuReply?
    }

    private struct MusicuReply: Decodable {
        let code: Int?
        let data: MusicuData?
    }

    private struct MusicuData: Decodable {
        let lyric: String?
        let trans: String?
    }
}
