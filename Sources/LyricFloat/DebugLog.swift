import Foundation

/// Opt-in stderr logging, enabled with LYRICFLOAT_DEBUG=1.
enum DebugLog {
    static let isEnabled = ProcessInfo.processInfo.environment["LYRICFLOAT_DEBUG"] == "1"

    static func log(_ message: @autoclosure () -> String) {
        guard isEnabled else { return }
        let line = "[\(Date())] \(message())\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
}
