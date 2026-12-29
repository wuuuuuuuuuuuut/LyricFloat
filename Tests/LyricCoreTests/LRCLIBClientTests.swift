import Foundation
import Testing
@testable import LyricCore

@Suite(.serialized) struct LRCLIBClientTests {
    private func record(
        id: Int = 1,
        title: String = "晴天",
        artist: String = "周杰伦",
        album: String = "叶惠美",
        duration: Double = 270,
        instrumental: Bool = false,
        synced: String? = "[00:01.00]故事的小黄花"
    ) -> LyricsRecord {
        LyricsRecord(
            id: id,
            trackName: title,
            artistName: artist,
            albumName: album,
            duration: duration,
            instrumental: instrumental,
            hasWordSync: false,
            plainLyrics: nil,
            syncedLyrics: synced
        )
    }

    @Test func candidateScoringRejectsWrongArtist() {
        let query = TrackQuery(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 270)
        let cover = record(artist: "林俊杰")

        #expect(LRCLIBClient.candidateScore(cover, for: query) == nil)
    }

    @Test func candidateScoringRejectsWrongTitleAndInstrumental() {
        let query = TrackQuery(title: "晴天", artist: "周杰伦", duration: 270)

        #expect(LRCLIBClient.candidateScore(record(title: "七里香"), for: query) == nil)
        #expect(LRCLIBClient.candidateScore(record(synced: nil), for: query) == nil)
        #expect(LRCLIBClient.candidateScore(record(instrumental: true), for: query) == nil)
    }

    @Test func candidateScoringPrefersExactAndRejectsFarDuration() {
        let query = TrackQuery(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 270)
        let exact = record(duration: 270)
        let live = record(title: "晴天 (Live)", duration: 275)
        let far = record(duration: 299)

        let exactScore = LRCLIBClient.candidateScore(exact, for: query)
        let liveScore = LRCLIBClient.candidateScore(live, for: query)

        #expect(exactScore != nil)
        #expect(liveScore != nil)
        #expect((exactScore ?? 0) > (liveScore ?? 0))
        #expect(LRCLIBClient.candidateScore(far, for: query) == nil)
    }

    @Test func cleanedTitleRemovesEditionSuffixes() {
        #expect(LRCLIBClient.cleanedTitle("Shape of You - Remastered 2015") == "Shape of You")
        #expect(LRCLIBClient.cleanedTitle("晴天（Live）") == "晴天")
        #expect(LRCLIBClient.cleanedTitle("Hello (feat. Adele)") == "Hello")
        #expect(LRCLIBClient.cleanedTitle("Unchanged") == "Unchanged")
    }

    @Test func compactIgnoresPunctuationAndCase() {
        #expect(LRCLIBClient.compact("Don’t Stop Me Now!") == LRCLIBClient.compact("Don't stop me now"))
        #expect(LRCLIBClient.compact("Hello,  World") == "helloworld")
    }

    @Test func findSyncedLyricsFallsBackToSearch() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LRCLIBClient(
            baseURL: URL(string: "https://lrclib.test")!,
            session: session,
            userAgent: "LyricFloatTests/1.0"
        )

        let searchBody = """
        [{
          "id": 7,
          "trackName": "晴天",
          "artistName": "周杰伦",
          "albumName": "叶惠美",
          "duration": 270.0,
          "instrumental": false,
          "hasWordSync": false,
          "plainLyrics": null,
          "syncedLyrics": "[00:01.00]故事的小黄花"
        }]
        """

        let log = RequestLog()
        StubURLProtocol.handler = { request in
            log.append(request)
            let source = request.url?.absoluteString ?? ""
            if source.contains("/api/get") {
                return (404, ["Content-Type": "application/json"], Data(#"{"name":"TrackNotFound"}"#.utf8))
            }
            if source.contains("/api/search") {
                return (200, ["Content-Type": "application/json"], Data(searchBody.utf8))
            }
            return (500, [:], Data())
        }
        defer { StubURLProtocol.handler = nil }

        let query = TrackQuery(title: "晴天", artist: "周杰伦", album: "叶惠美", duration: 270)
        let match = try await client.findSyncedLyrics(for: query)

        #expect(match?.recordID == 7)
        #expect(match?.lyrics.lines.first?.text == "故事的小黄花")
        #expect(abs((match?.lyrics.lines.first?.time ?? -1) - 1.0) < 0.0001)

        #expect(log.requests.count == 2)
        #expect(log.requests.first?.value(forHTTPHeaderField: "User-Agent") == "LyricFloatTests/1.0")
        #expect(log.requests.first?.url?.path == "/api/get")
        #expect(log.requests.last?.url?.path == "/api/search")
    }

    @Test func findSyncedLyricsUsesDirectMatchWithoutSearching() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LRCLIBClient(
            baseURL: URL(string: "https://lrclib.test")!,
            session: session,
            userAgent: "LyricFloatTests/1.0"
        )

        let body = """
        {
          "id": 42,
          "trackName": "Shape of You",
          "artistName": "Ed Sheeran",
          "albumName": "Divide",
          "duration": 233.0,
          "instrumental": false,
          "hasWordSync": false,
          "plainLyrics": null,
          "syncedLyrics": "[00:01.00]The club isn't the best place"
        }
        """

        let log = RequestLog()
        StubURLProtocol.handler = { request in
            log.append(request)
            let source = request.url?.absoluteString ?? ""
            if source.contains("/api/get") {
                return (200, ["Content-Type": "application/json"], Data(body.utf8))
            }
            return (500, [:], Data())
        }
        defer { StubURLProtocol.handler = nil }

        let query = TrackQuery(title: "Shape of You", artist: "Ed Sheeran", album: "Divide", duration: 233.2)
        let match = try await client.findSyncedLyrics(for: query)

        #expect(match?.recordID == 42)
        #expect(match?.lyrics.lines.count == 1)
        #expect(log.requests.count == 1)

        let firstURL = try #require(log.requests.first?.url)
        let components = URLComponents(url: firstURL, resolvingAgainstBaseURL: false)
        #expect(components?.queryItems?.first(where: { $0.name == "duration" })?.value == "233")
        #expect(components?.queryItems?.first(where: { $0.name == "track_name" })?.value == "Shape of You")
    }
}

final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URLRequest] = []

    func append(_ request: URLRequest) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(request)
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, [String: String], Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = StubURLProtocol.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (status, headers, data) = handler(request)
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: status,
                  httpVersion: "HTTP/1.1",
                  headerFields: headers
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
