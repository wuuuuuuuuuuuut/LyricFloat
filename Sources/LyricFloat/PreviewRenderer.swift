import AppKit
import LyricCore

/// Development-only preview renderer: draws the same `LyricsView` into a PNG with
/// a stand-in wallpaper. Used for README screenshots without needing screen
/// recording permission. Run with: LyricFloat --snapshot <output.png>
@MainActor
enum PreviewRenderer {
    enum PreviewError: Error {
        case bitmapCreationFailed
    }

    static func writeDemo(to path: String) throws {
        try write(model: demoModel(), to: path)
    }

    static func writeHoverDemo(to path: String) throws {
        try write(model: demoModel(), to: path, hover: true)
    }

    static func writeTransparentDemo(to path: String) throws {
        try write(model: demoModel(), to: path, transparent: true)
    }

    /// Renders a frame captured in the middle of a line-change scroll
    /// transition (used to eyeball the animation without screen recording).
    static func writeTransitionMidpoint(to path: String) throws {
        let lyrics = LRCParser.parse(DemoData.lrc)
        func model(at position: TimeInterval) -> LyricsPanelModel {
            let neighbors = lyrics.neighbors(at: position)
            return LyricsPanelModel(
                content: .lyrics(
                    previous: neighbors.previous?.text,
                    current: neighbors.current?.text,
                    next: neighbors.next?.text,
                    source: LyricsSource.demo.displayName,
                    index: lyrics.index(at: position) ?? -1
                ),
                trackTitle: "桌面歌词（Demo）",
                trackArtist: "LyricFloat"
            )
        }

        let panelWidth: CGFloat = 640
        let textView = LyricsView(frame: NSRect(x: 0, y: 0, width: panelWidth, height: 100))
        textView.topChromeHeight = 40
        textView.model = model(at: 8.5)
        textView.frame.size.height = textView.requiredHeight(forWidth: panelWidth)
        textView.model = model(at: 12.5)
        let panelHeight = textView.requiredHeight(forWidth: panelWidth)
        textView.frame.size.height = panelHeight

        // First display starts the transition; the second one draws a frame
        // roughly 40% through it.
        textView.display()
        Thread.sleep(forTimeInterval: 0.17)
        textView.display()

        let snapshot = NSImage(size: textView.bounds.size)
        if let rep = textView.bitmapImageRepForCachingDisplay(in: textView.bounds) {
            textView.cacheDisplay(in: textView.bounds, to: rep)
            snapshot.addRepresentation(rep)
        }
        defer { textView.cancelAnimations() }

        let canvas = NSSize(width: 1200, height: 800)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(canvas.width),
            pixelsHigh: Int(canvas.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw PreviewError.bitmapCreationFailed
        }
        bitmap.size = canvas
        let rect = NSRect(
            x: (canvas.width - panelWidth) / 2,
            y: (canvas.height - panelHeight) / 2,
            width: panelWidth,
            height: panelHeight
        )

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        drawBackdrop(in: NSRect(origin: .zero, size: canvas))
        NSColor(calibratedWhite: 0.035, alpha: 0.84).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 24, yRadius: 24).fill()
        snapshot.draw(in: rect)
        drawChromePreview(
            in: rect,
            title: "桌面歌词（Demo）",
            artist: "LyricFloat",
            hover: false,
            transparent: false
        )

        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw PreviewError.bitmapCreationFailed
        }
        try data.write(to: URL(fileURLWithPath: path))
    }

    private static func demoModel() -> LyricsPanelModel {
        let lyrics = LRCParser.parse(DemoData.lrc)
        let position = 12.6
        let neighbors = lyrics.neighbors(at: position)
        return LyricsPanelModel(
            content: .lyrics(
                previous: neighbors.previous?.text,
                current: neighbors.current?.text,
                next: neighbors.next?.text,
                source: LyricsSource.demo.displayName,
                index: lyrics.index(at: position) ?? -1
            ),
            trackTitle: "桌面歌词（Demo）",
            trackArtist: "LyricFloat"
        )
    }

    static func write(
        model: LyricsPanelModel,
        to path: String,
        hover: Bool = false,
        transparent: Bool = false
    ) throws {
        let canvas = NSSize(width: 1200, height: 800)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(canvas.width),
            pixelsHigh: Int(canvas.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw PreviewError.bitmapCreationFailed
        }
        bitmap.size = canvas

        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw PreviewError.bitmapCreationFailed
        }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context

        let fullRect = NSRect(origin: .zero, size: canvas)
        drawBackdrop(in: fullRect)

        let panelWidth: CGFloat = 640
        let textView = LyricsView(frame: NSRect(x: 0, y: 0, width: panelWidth, height: 100))
        textView.topChromeHeight = 40
        textView.usesTextShadow = transparent
        textView.showsSourceLabel = !transparent
        textView.model = model
        let panelHeight = textView.requiredHeight(forWidth: panelWidth)
        let panelRect = NSRect(
            x: (canvas.width - panelWidth) / 2,
            y: (canvas.height - panelHeight) / 2,
            width: panelWidth,
            height: panelHeight
        )

        if !transparent {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
            shadow.shadowBlurRadius = 36
            shadow.shadowOffset = NSSize(width: 0, height: -16)
            shadow.set()
            NSColor(calibratedWhite: 0.035, alpha: 0.84).setFill()
            NSBezierPath(roundedRect: panelRect, xRadius: 24, yRadius: 24).fill()
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.withAlphaComponent(0.10).setStroke()
            let border = NSBezierPath(
                roundedRect: panelRect.insetBy(dx: 0.5, dy: 0.5),
                xRadius: 23.5,
                yRadius: 23.5
            )
            border.lineWidth = 1
            border.stroke()
        }

        textView.frame = NSRect(origin: .zero, size: panelRect.size)
        if let textBitmap = textView.bitmapImageRepForCachingDisplay(in: textView.bounds) {
            textView.cacheDisplay(in: textView.bounds, to: textBitmap)
            let textImage = NSImage(size: textView.bounds.size)
            textImage.addRepresentation(textBitmap)
            textImage.draw(in: panelRect)
        }

        // With the glass hidden, the title bar disappears at rest and only
        // returns while hovering. Don't draw it into the resting preview.
        if !transparent || hover {
            drawChromePreview(
                in: panelRect,
                title: model.trackTitle,
                artist: model.trackArtist,
                hover: hover,
                transparent: transparent
            )
        }

        // A tiny wordmark, kept out of the panel itself.
        let caption = NSAttributedString(
            string: "LyricFloat  ·  Apple Music 桌面歌词",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.42),
            ]
        )
        caption.draw(at: NSPoint(x: 48, y: 34))

        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw PreviewError.bitmapCreationFailed
        }
        try data.write(to: URL(fileURLWithPath: path))
    }

    private static func drawChromePreview(
        in panelRect: NSRect,
        title: String?,
        artist: String?,
        hover: Bool,
        transparent: Bool
    ) {
        let chromeHeight: CGFloat = 40
        let chrome = LyricsChromeView(
            frame: NSRect(x: 0, y: 0, width: panelRect.width, height: chromeHeight)
        )
        chrome.alphaValue = 1
        chrome.setTrack(title: title, artist: artist)
        chrome.setBackgroundHidden(transparent, animated: false)
        chrome.setTransportVisible(hover, animated: false)
        chrome.layoutSubtreeIfNeeded()

        guard let bitmap = chrome.bitmapImageRepForCachingDisplay(in: chrome.bounds) else { return }
        chrome.cacheDisplay(in: chrome.bounds, to: bitmap)
        let image = NSImage(size: chrome.bounds.size)
        image.addRepresentation(bitmap)
        image.draw(in: NSRect(
            x: panelRect.minX,
            y: panelRect.maxY - chromeHeight,
            width: panelRect.width,
            height: chromeHeight
        ))
    }

    private static func drawBackdrop(in rect: NSRect) {
        let colors = [
            NSColor(calibratedRed: 0.03, green: 0.05, blue: 0.11, alpha: 1),
            NSColor(calibratedRed: 0.08, green: 0.07, blue: 0.18, alpha: 1),
            NSColor(calibratedRed: 0.21, green: 0.09, blue: 0.16, alpha: 1),
        ]
        NSGradient(colors: colors)?.draw(in: rect, angle: 55)

        drawGlow(
            center: NSPoint(x: rect.width * 0.78, y: rect.height * 0.82),
            radius: 430,
            color: NSColor(calibratedRed: 0.20, green: 0.36, blue: 0.95, alpha: 0.42)
        )
        drawGlow(
            center: NSPoint(x: rect.width * 0.16, y: rect.height * 0.16),
            radius: 400,
            color: NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.26, alpha: 0.30)
        )
        drawGlow(
            center: NSPoint(x: rect.width * 0.52, y: rect.height * 0.42),
            radius: 320,
            color: NSColor(calibratedRed: 0.42, green: 0.20, blue: 0.80, alpha: 0.22)
        )
    }

    private static func drawGlow(center: NSPoint, radius: CGFloat, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let gradientColors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: gradientColors,
            locations: [0, 1]
        ) else { return }
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: radius,
            options: []
        )
    }
}
