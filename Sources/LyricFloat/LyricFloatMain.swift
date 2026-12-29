import AppKit
import Darwin

@main
struct LyricFloatMain {
    @MainActor
    static func main() {
        let application = NSApplication.shared

        // Development helper: render a preview PNG using the real LyricsView.
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
            do {
                try PreviewRenderer.writeDemo(to: arguments[index + 1])
                print("Wrote preview to \(arguments[index + 1])")
                return
            } catch {
                FileHandle.standardError.write(Data("Snapshot failed: \(error)\n".utf8))
                exit(1)
            }
        }
        if let index = arguments.firstIndex(of: "--snapshot-hover"), index + 1 < arguments.count {
            do {
                try PreviewRenderer.writeHoverDemo(to: arguments[index + 1])
                print("Wrote hover preview to \(arguments[index + 1])")
                return
            } catch {
                FileHandle.standardError.write(Data("Snapshot failed: \(error)\n".utf8))
                exit(1)
            }
        }
        if let index = arguments.firstIndex(of: "--snapshot-transparent"), index + 1 < arguments.count {
            do {
                try PreviewRenderer.writeTransparentDemo(to: arguments[index + 1])
                print("Wrote transparent preview to \(arguments[index + 1])")
                return
            } catch {
                FileHandle.standardError.write(Data("Snapshot failed: \(error)\n".utf8))
                exit(1)
            }
        }
        if let index = arguments.firstIndex(of: "--snapshot-transition"), index + 1 < arguments.count {
            do {
                try PreviewRenderer.writeTransitionMidpoint(to: arguments[index + 1])
                print("Wrote transition preview to \(arguments[index + 1])")
                return
            } catch {
                FileHandle.standardError.write(Data("Snapshot failed: \(error)\n".utf8))
                exit(1)
            }
        }

        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
