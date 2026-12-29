import Foundation
import LyricCore

/// Ties together:
/// 1. a 0.5 s poll of Apple Music,
/// 2. an asynchronous lyrics lookup whenever the track changes,
/// 3. a 0.1 s local-clock render tick for glow-free(ish) but smooth line changes.
@MainActor
final class LyricsEngine {
    private let panel: LyricsPanelController
    private let source: PlaybackSource
    private let provider: LyricsProviding

    private var reading: PlaybackReading = .notRunning
    private var pollTask: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?

    private var fetchTask: Task<Void, Never>?
    private var fetchToken = 0
    private var activeKey: String?
    private var activeQuery: TrackQuery?

    private enum Phase {
        case idle
        case loading
        case loaded(LyricsMatch)
        case notFound(LyricsLookupOutcome)
        case failed(String)
    }

    private var phase: Phase = .idle
    private var lastModel: LyricsPanelModel?

    init(panel: LyricsPanelController, source: PlaybackSource, provider: LyricsProviding) {
        self.panel = panel
        self.source = source
        self.provider = provider
    }

    func start() {
        guard pollTask == nil else { return }

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                self.poll()
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }

        renderTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                self.render()
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        renderTask?.cancel()
        fetchTask?.cancel()
        pollTask = nil
        renderTask = nil
        fetchTask = nil
    }

    func refreshCurrentTrack() {
        guard let activeQuery else { return }
        beginFetch(activeQuery, forceRefresh: true)
        render()
    }

    // MARK: - Apple Music polling

    private func poll() {
        let newReading = source.read()
        reading = newReading

        guard let snapshot = newReading.snapshot else {
            if activeKey != nil {
                fetchTask?.cancel()
                fetchTask = nil
                fetchToken += 1
                activeKey = nil
                activeQuery = nil
                phase = .idle
            }
            return
        }

        let query = TrackQuery(
            title: snapshot.title,
            artist: snapshot.artist,
            album: snapshot.album,
            duration: snapshot.duration
        )
        let key = query.cacheKey
        if activeKey != key {
            activeKey = key
            activeQuery = query
            beginFetch(query, forceRefresh: false)
        }
    }

    // MARK: - Lyrics lookup

    private func beginFetch(_ query: TrackQuery, forceRefresh: Bool) {
        fetchTask?.cancel()
        fetchToken += 1
        let token = fetchToken
        phase = .loading

        let provider = self.provider
        fetchTask = Task { [weak self] in
            do {
                let outcome = try await provider.lyrics(for: query, forceRefresh: forceRefresh)
                guard let self, self.fetchToken == token, self.activeKey == query.cacheKey else { return }
                if let match = outcome.match, !match.lyrics.isEmpty {
                    self.phase = .loaded(match)
                } else {
                    self.phase = .notFound(outcome)
                }
                self.render()
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.fetchToken == token, self.activeKey == query.cacheKey else { return }
                self.phase = .failed(Self.message(for: error))
                self.render()
            }
        }
    }

    // MARK: - Rendering

    private func render() {
        let model: LyricsPanelModel

        if let snapshot = reading.snapshot {
            let trackLine = Self.trackLine(for: snapshot)
            switch phase {
            case .loading:
                model = LyricsPanelModel(content: .message(title: "正在寻找歌词…", detail: trackLine))
            case .notFound(let outcome):
                model = LyricsPanelModel(
                    content: .message(
                        title: "没有找到带时间轴的歌词",
                        detail: Self.notFoundDetail(outcome: outcome, trackLine: trackLine)
                    )
                )
            case .failed(let reason):
                model = LyricsPanelModel(
                    content: .message(title: "歌词匹配失败", detail: reason + "\n" + trackLine)
                )
            case .loaded(let match):
                let position = Self.position(of: snapshot, isPlaying: reading.isPlaying)
                let index = match.lyrics.index(at: position) ?? -1
                let neighbors = match.lyrics.neighbors(at: position)
                model = LyricsPanelModel(
                    content: .lyrics(
                        previous: neighbors.previous?.text,
                        current: neighbors.current?.text,
                        next: neighbors.next?.text,
                        source: match.source.displayName,
                        index: index
                    )
                )
            case .idle:
                model = LyricsPanelModel(content: .message(title: "正在等待播放…", detail: trackLine))
            }
        } else {
            switch reading {
            case .notRunning:
                model = LyricsPanelModel(
                    content: .message(
                        title: "Apple Music 未在运行",
                        detail: "打开 Apple Music 播放歌曲，歌词会出现在桌面上"
                    )
                )
            case .stopped:
                model = LyricsPanelModel(
                    content: .message(
                        title: "Apple Music 未在播放",
                        detail: "播放一首歌，歌词就会出现在这里"
                    )
                )
            case .permissionDenied:
                model = LyricsPanelModel(
                    content: .message(
                        title: "需要授权读取 Apple Music",
                        detail: "打开 系统设置 › 隐私与安全性 › 自动化，允许 LyricFloat 控制「音乐」。\n授权后这里会自动恢复。"
                    )
                )
            case .failure(let message):
                model = LyricsPanelModel(
                    content: .message(title: "读取 Apple Music 失败", detail: message)
                )
            case .playing(let snapshot), .paused(let snapshot):
                model = LyricsPanelModel(
                    content: .message(title: "正在等待播放…", detail: Self.trackLine(for: snapshot))
                )
            }
        }

        let snapshot = reading.snapshot
        let displayModel = LyricsPanelModel(
            content: model.content,
            trackTitle: snapshot?.title,
            trackArtist: snapshot?.artist
        )
        guard displayModel != lastModel else { return }
        lastModel = displayModel
        panel.update(model: displayModel)
    }

    private static func trackLine(for snapshot: PlaybackSnapshot) -> String {
        let artist = snapshot.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        return artist.isEmpty ? snapshot.title : "\(snapshot.title) — \(artist)"
    }

    private static func notFoundDetail(outcome: LyricsLookupOutcome, trackLine: String) -> String {
        var lines = [trackLine]
        if !outcome.attemptedSources.isEmpty {
            lines.append("已尝试：" + outcome.attemptedSources.map(\.displayName).joined(separator: " → "))
        }
        if !outcome.failures.isEmpty {
            let reasons = outcome.failures.prefix(2)
                .map { "\($0.source.displayName)：\($0.reason)" }
                .joined(separator: "；")
            lines.append(reasons)
        } else {
            lines.append("这些来源都没有收录这首歌的时间轴歌词")
        }
        return lines.joined(separator: "\n")
    }

    private static func position(of snapshot: PlaybackSnapshot, isPlaying: Bool) -> TimeInterval {
        var position = snapshot.position
        if isPlaying {
            // Polling happens every 0.5 s; in between, advance the cursor locally.
            position += Date().timeIntervalSince(snapshot.sampledAt)
        }
        position = max(0, position)
        if snapshot.duration > 0 {
            position = min(position, snapshot.duration)
        }
        return position
    }

    private static func message(for error: Error) -> String {
        if let error = error as? LRCLIBError, let description = error.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
