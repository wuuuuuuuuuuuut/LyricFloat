import AppKit
import Foundation

struct PlaybackSnapshot: Equatable {
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let position: TimeInterval
    let sampledAt: Date
}

enum PlaybackReading {
    case notRunning
    case stopped
    case playing(PlaybackSnapshot)
    case paused(PlaybackSnapshot)
    case permissionDenied
    case failure(String)
}

extension PlaybackReading {
    var snapshot: PlaybackSnapshot? {
        switch self {
        case .playing(let snapshot), .paused(let snapshot):
            return snapshot
        default:
            return nil
        }
    }

    var isPlaying: Bool {
        if case .playing = self { return true }
        return false
    }
}

protocol PlaybackSource {
    func read() -> PlaybackReading
}

/// Reads the current track from Apple Music through its public AppleScript interface.
///
/// This intentionally does *not* use `MediaRemote` (private) or Apple Music's own
/// lyrics. `NSAppleScript` is stable, documented, and gives us title/artist/album,
/// duration, position and play state in one round trip.
final class MusicPlaybackSource: PlaybackSource {
    private static let fieldSeparator = "\u{1F}"

    private let script: NSAppleScript?

    init() {
        let source = """
        set fieldSeparator to ASCII character 31
        tell application "Music"
            set currentState to player state
            if currentState is stopped then return "stopped"
            try
                set currentTrack to current track
            on error
                return "stopped"
            end try
            set trackName to ""
            set trackArtist to ""
            set trackAlbum to ""
            set trackDuration to "0"
            set trackPosition to "0"
            try
                set trackName to (name of currentTrack) as text
            end try
            try
                set trackArtist to (artist of currentTrack) as text
            end try
            try
                set trackAlbum to (album of currentTrack) as text
            end try
            try
                set trackDuration to (duration of currentTrack) as text
            end try
            try
                set trackPosition to (player position) as text
            end try
            if currentState is playing then
                set stateName to "playing"
            else
                set stateName to "paused"
            end if
            return stateName & fieldSeparator & trackName & fieldSeparator & trackArtist & fieldSeparator & trackAlbum & fieldSeparator & trackDuration & fieldSeparator & trackPosition
        end tell
        """
        self.script = NSAppleScript(source: source)
    }

    func read() -> PlaybackReading {
        let music = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
        guard !music.isEmpty else { return .notRunning }
        guard let script else { return .failure("无法初始化 AppleScript") }

        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)

        if let errorInfo {
            let number = (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? 0
            if number == -1743 || number == -1744 {
                // errAEEventNotPermitted / errAEEventWouldRequireUserConsent
                return .permissionDenied
            }
            let message = (errorInfo[NSAppleScript.errorMessage] as? String)
                ?? (errorInfo[NSAppleScript.errorBriefMessage] as? String)
                ?? "AppleScript 错误 \(number)"
            return .failure(message)
        }

        let output = descriptor.stringValue ?? ""
        if output == "stopped" { return .stopped }

        let fields = output.components(separatedBy: Self.fieldSeparator)
        guard fields.count >= 6 else { return .failure("无法解析 Apple Music 返回的信息") }

        func field(_ index: Int) -> String {
            fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let state = field(0)
        let title = field(1)
        if title.isEmpty { return .stopped }

        let snapshot = PlaybackSnapshot(
            title: title,
            artist: field(2),
            album: field(3),
            duration: max(0, Double(field(4)) ?? 0),
            position: max(0, Double(field(5)) ?? 0),
            sampledAt: Date()
        )
        return state == "playing" ? .playing(snapshot) : .paused(snapshot)
    }
}

/// A self-contained playback source for `--demo`, so the UI can be tried without
/// touching a real music library (and without an Automation prompt).
final class DemoPlaybackSource: PlaybackSource {
    private let startedAt = Date()
    private let totalDuration: TimeInterval = 52

    func read() -> PlaybackReading {
        let elapsed = Date().timeIntervalSince(startedAt)
        let position = elapsed.truncatingRemainder(dividingBy: totalDuration)
        let snapshot = PlaybackSnapshot(
            title: "桌面歌词（Demo）",
            artist: "LyricFloat",
            album: "LyricFloat Demo",
            duration: totalDuration,
            position: position,
            sampledAt: Date()
        )
        return .playing(snapshot)
    }
}
