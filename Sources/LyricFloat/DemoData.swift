import LyricCore

enum DemoData {
    static let lrc = """
    [00:00.00]把歌词轻轻放在桌面上
    [00:04.00]不挡住画面 也不错过一句
    [00:08.00]此刻 Apple Music 正在播放
    [00:12.00]歌词不是 Apple 给的 是热心人听的
    [00:12.00]Lyrics are not from Apple — they are transcribed by volunteers.
    [00:16.00]LRCLIB 收着全世界听写的歌词
    [00:20.00]一屏三行 最亮的是正在唱的那一句
    [00:24.00]拖动它，换个喜欢的位置
    [00:28.00]菜单栏的图标里，可以随时让它退场
    [00:32.00]暂停时它停住 切歌时它重新找词
    [00:36.00]下一句还没来 就先把这一句唱完
    [00:40.00]这是一段演示用的原创新词
    [00:44.00]真好，桌面终于有歌词了
    """

    static let match = LyricsMatch(rawLRC: lrc, recordID: nil, source: .demo)
}

struct DemoLyricsProvider: LyricsProviding {
    func lyrics(for query: TrackQuery, forceRefresh: Bool) async throws -> LyricsLookupOutcome {
        LyricsLookupOutcome(match: DemoData.match, attemptedSources: [.demo], failures: [])
    }
}
