import Foundation

/// Reads from the open community [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db).
///
/// The database is indexed by platform track IDs rather than searchable by song
/// name. The NetEase provider therefore looks up a matching NetEase song first
/// and then asks this client for the CC0 community version of that track.
///
/// For each ID we try `ncm-lyrics/<id>.ttml` (which carries translations and
/// word timings) before the simpler `.lrc` conversion.
public final class AMLLLyricsClient: @unchecked Sendable {
    public static let defaultBaseURLs: [URL] = [
        URL(string: "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main")!,
        URL(string: "https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main")!,
    ]

    private let baseURLs: [URL]
    private let session: URLSession
    private let userAgent: String

    public init(
        baseURLs: [URL] = AMLLLyricsClient.defaultBaseURLs,
        session: URLSession = .shared,
        userAgent: String = LRCLIBClient.defaultUserAgent
    ) {
        self.baseURLs = baseURLs
        self.session = session
        self.userAgent = userAgent
    }

    public func lyrics(forNeteaseID id: Int) async -> LyricsMatch? {
        await lyrics(platform: "ncm-lyrics", identifier: String(id), recordID: id)
    }

    public func lyrics(forQQMusicID mid: String) async -> LyricsMatch? {
        await lyrics(platform: "qq-lyrics", identifier: mid, recordID: nil)
    }

    private func lyrics(platform: String, identifier: String, recordID: Int?) async -> LyricsMatch? {
        for ext in ["ttml", "lrc"] {
            if Task.isCancelled { return nil }
            for baseURL in baseURLs {
                do {
                    guard let data = try await download(
                        baseURL: baseURL,
                        platform: platform,
                        identifier: identifier,
                        ext: ext
                    ) else {
                        // 404: this format does not exist in the database.
                        // Trying the mirror for an absent file would just 404 too.
                        break
                    }
                    let raw = String(decoding: data, as: UTF8.self)
                    let lyrics: Lyrics
                    if ext == "ttml" {
                        lyrics = TTMLParser.parse(data)
                    } else {
                        lyrics = LRCParser.parse(raw)
                    }
                    if !lyrics.isEmpty {
                        return LyricsMatch(
                            lyrics: lyrics,
                            rawLRC: raw,
                            recordID: recordID,
                            source: .amll
                        )
                    }
                } catch {
                    // AMLL is an optional enhancement. On a network error try the
                    // next mirror for this format, then fall back to the provider.
                    if Task.isCancelled { return nil }
                    continue
                }
            }
        }
        return nil
    }

    private func download(baseURL: URL, platform: String, identifier: String, ext: String) async throws -> Data? {
        let url = baseURL
            .appendingPathComponent(platform, isDirectory: true)
            .appendingPathComponent(identifier, isDirectory: false)
            .appendingPathExtension(ext)

        var request = URLRequest(url: url)
        request.timeoutInterval = 4
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }

        guard let http = response as? HTTPURLResponse else {
            throw LyricsProviderError("AMLL 返回了无法识别的响应")
        }
        if http.statusCode == 404 { return nil }
        guard (200..<300).contains(http.statusCode) else {
            throw LyricsProviderError("AMLL 暂时不可用（HTTP \(http.statusCode)）")
        }
        return data
    }
}
