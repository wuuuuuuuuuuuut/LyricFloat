import AppKit

// Generates the 1024×1024 source image for LyricFloat's app icon.
// Usage: swiftc -parse-as-library scripts/make-icon.swift -o /tmp/make-icon
//        /tmp/make-icon out.png

@main
struct IconMaker {
    @MainActor
    static func main() {
        let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png")
        let pixels = 1024
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else {
            FileHandle.standardError.write(Data("Could not create bitmap\n".utf8))
            exit(1)
        }

        rep.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw(canvas: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("Could not encode PNG\n".utf8))
            exit(1)
        }
        do {
            try data.write(to: output)
        } catch {
            FileHandle.standardError.write(Data("Could not write \(output.path): \(error)\n".utf8))
            exit(1)
        }
    }

    @MainActor
    private static func draw(canvas: NSRect) {
        NSColor.clear.setFill()
        canvas.fill()

        let rect = canvas.insetBy(dx: 96, dy: 96)
        let path = NSBezierPath(roundedRect: rect, xRadius: 190, yRadius: 190)

        // Soft drop shadow under the rounded tile.
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 34
        shadow.shadowOffset = NSSize(width: 0, height: -16)
        shadow.set()
        NSColor.black.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        // Gradient tile.
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        if let gradient = NSGradient(colors: [
            NSColor(calibratedRed: 0.19, green: 0.23, blue: 0.85, alpha: 1),
            NSColor(calibratedRed: 0.47, green: 0.19, blue: 0.77, alpha: 1),
            NSColor(calibratedRed: 0.91, green: 0.30, blue: 0.27, alpha: 1),
        ]) {
            gradient.draw(in: rect, angle: -55)
        }
        drawGlow(
            center: NSPoint(x: rect.maxX - 150, y: rect.maxY - 170),
            radius: 380,
            color: NSColor(calibratedRed: 0.27, green: 0.86, blue: 0.96, alpha: 0.38)
        )
        drawGlow(
            center: NSPoint(x: rect.minX + 160, y: rect.minY + 130),
            radius: 330,
            color: NSColor(calibratedRed: 1.0, green: 0.63, blue: 0.24, alpha: 0.36)
        )

        // Three lyric lines; the middle one is the "current" highlighted line.
        let lines: [(width: CGFloat, height: CGFloat, centerY: CGFloat, gold: Bool)] = [
            (430, 62, 614, false),
            (540, 86, 512, true),
            (360, 62, 410, false),
        ]

        for line in lines {
            let bar = NSRect(
                x: (canvas.width - line.width) / 2,
                y: line.centerY - line.height / 2,
                width: line.width,
                height: line.height
            )
            let barPath = NSBezierPath(roundedRect: bar, xRadius: line.height / 2, yRadius: line.height / 2)
            if line.gold {
                NSGraphicsContext.saveGraphicsState()
                let glow = NSShadow()
                glow.shadowColor = NSColor(calibratedRed: 1.0, green: 0.76, blue: 0.32, alpha: 0.55)
                glow.shadowBlurRadius = 34
                glow.shadowOffset = .zero
                glow.set()
                NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.44, alpha: 1).setFill()
                barPath.fill()
                NSGraphicsContext.restoreGraphicsState()
                NSColor(calibratedRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.30).setStroke()
                barPath.lineWidth = 2
                barPath.stroke()
            } else {
                NSColor.white.withAlphaComponent(0.55).setFill()
                barPath.fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        // Thin light rim.
        NSColor.white.withAlphaComponent(0.20).setStroke()
        path.lineWidth = 3
        path.stroke()
    }

    @MainActor
    private static func drawGlow(center: NSPoint, radius: CGFloat, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let colors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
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
