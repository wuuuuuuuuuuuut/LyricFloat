import Foundation

/// Where a set of synced lyrics came from. Persisted with cached lyrics so the
/// panel can show provenance after a relaunch.
public enum LyricsSource: String, Codable, CaseIterable, Sendable {
    case lrclib
    case amll
    case netease
    case qqMusic
    case demo

    public var displayName: String {
        switch self {
        case .lrclib: return "LRCLIB"
        case .amll: return "AMLL TTML DB"
        case .netease: return "网易云音乐"
        case .qqMusic: return "QQ 音乐"
        case .demo: return "演示歌词"
        }
    }
}

/// Small `LocalizedError` wrapper for provider failures that don't have a
/// dedicated error type.
public struct LyricsProviderError: Error, LocalizedError, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}
