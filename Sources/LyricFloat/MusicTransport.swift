import AppKit
import Foundation

enum TransportCommand {
    case previous
    case playPause
    case next
}

/// Sends playback commands to Apple Music through the same public AppleScript
/// interface used for reading playback state.
@MainActor
enum MusicTransport {
    static func perform(_ command: TransportCommand) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            return
        }

        let statement: String
        switch command {
        case .previous: statement = "previous track"
        case .playPause: statement = "playpause"
        case .next: statement = "next track"
        }

        let source = """
        with timeout of 4 seconds
            tell application "Music"
                \(statement)
            end tell
        end timeout
        """
        guard let script = NSAppleScript(source: source) else { return }
        var errorInfo: NSDictionary?
        script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "unknown"
            DebugLog.log("MusicTransport \(statement) failed: \(message)")
        }
    }
}
