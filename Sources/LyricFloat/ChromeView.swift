import AppKit

// MARK: - Hover tracking for the whole panel

/// Root content view. A tracking area (active even when the app isn't) is all
/// the machinery needed to show/hide the transport controls on hover.
final class HoverPanelView: NSView {
    var onHoverChange: ((Bool) -> Void)?
    private var hoverTrackingArea: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
    }
}

// MARK: - Traffic-light buttons

final class TrafficLightButton: NSButton {
    enum Kind {
        case close
        case minimize
        case background

        var fillColor: NSColor {
            switch self {
            case .close: return NSColor(calibratedRed: 1.00, green: 0.37, blue: 0.34, alpha: 1)
            case .minimize: return NSColor(calibratedRed: 1.00, green: 0.73, blue: 0.18, alpha: 1)
            case .background: return NSColor(calibratedRed: 0.17, green: 0.78, blue: 0.25, alpha: 1)
            }
        }

        var toolTip: String {
            switch self {
            case .close: return "关闭窗口（保留菜单栏图标）"
            case .minimize: return "最小化"
            case .background: return "隐藏背景（仅歌词）"
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .close: return "关闭"
            case .minimize: return "最小化"
            case .background: return "隐藏背景"
            }
        }
    }

    let kind: Kind
    var isBackgroundHidden = false {
        didSet {
            guard kind == .background, isBackgroundHidden != oldValue else { return }
            toolTip = isBackgroundHidden ? "显示背景" : "隐藏背景（仅歌词）"
            setAccessibilityLabel(isBackgroundHidden ? "显示背景" : "隐藏背景")
            needsDisplay = true
        }
    }

    private var trackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet { if isHovered != oldValue { needsDisplay = true } }
    }

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        isBordered = false
        title = ""
        setButtonType(.momentaryChange)
        focusRingType = .none
        toolTip = kind.toolTip
        setAccessibilityLabel(kind.accessibilityLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func draw(_ dirtyRect: NSRect) {
        let diameter = min(bounds.width, bounds.height) - 3
        let circleRect = NSRect(
            x: bounds.midX - diameter / 2,
            y: bounds.midY - diameter / 2,
            width: diameter,
            height: diameter
        )
        let circle = NSBezierPath(ovalIn: circleRect)

        var color = kind.fillColor
        if isHighlighted,
           let dimmed = kind.fillColor.blended(withFraction: 0.16, of: .black) {
            color = dimmed
        }
        color.setFill()
        circle.fill()

        guard isHovered || isHighlighted else { return }

        let inset = diameter * 0.29
        let glyphRect = circleRect.insetBy(dx: inset, dy: inset)
        let glyphColor = NSColor.black.withAlphaComponent(0.55)
        let lineWidth = max(1.0, diameter * 0.085)

        switch kind {
        case .close:
            let glyph = NSBezierPath()
            glyph.lineCapStyle = .round
            glyph.lineJoinStyle = .round
            glyph.lineWidth = lineWidth
            glyph.move(to: NSPoint(x: glyphRect.minX, y: glyphRect.minY))
            glyph.line(to: NSPoint(x: glyphRect.maxX, y: glyphRect.maxY))
            glyph.move(to: NSPoint(x: glyphRect.minX, y: glyphRect.maxY))
            glyph.line(to: NSPoint(x: glyphRect.maxX, y: glyphRect.minY))
            glyphColor.setStroke()
            glyph.stroke()

        case .minimize:
            let glyph = NSBezierPath()
            glyph.lineCapStyle = .round
            glyph.lineWidth = lineWidth
            glyph.move(to: NSPoint(x: glyphRect.minX, y: glyphRect.midY))
            glyph.line(to: NSPoint(x: glyphRect.maxX, y: glyphRect.midY))
            glyphColor.setStroke()
            glyph.stroke()

        case .background:
            let ring = NSBezierPath(ovalIn: glyphRect)
            ring.lineWidth = lineWidth
            glyphColor.setStroke()
            ring.stroke()
            if isBackgroundHidden {
                let inner = glyphRect.insetBy(dx: glyphRect.width * 0.30, dy: glyphRect.height * 0.30)
                glyphColor.setFill()
                NSBezierPath(ovalIn: inner).fill()
            }
        }
    }
}

// MARK: - Transport icon button

final class ChromeIconButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet { if isHovered != oldValue { applyHoverAppearance() } }
    }

    init(symbolName: String, tooltip: String, pointSize: CGFloat = 12.5) {
        super.init(frame: NSRect(x: 0, y: 0, width: 28, height: 28))

        isBordered = false
        title = ""
        setButtonType(.momentaryChange)
        focusRingType = .none
        imagePosition = .imageOnly
        toolTip = tooltip
        setAccessibilityLabel(tooltip)

        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        symbol?.isTemplate = true
        image = symbol
        contentTintColor = NSColor.white.withAlphaComponent(0.78)

        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Transport controls fade in/out on hover; a fully faded button must
        // not swallow clicks intended for the lyrics under it.
        guard alphaValue > 0.05 else { return nil }
        return super.hitTest(point)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    private func applyHoverAppearance() {
        layer?.backgroundColor = NSColor.white.withAlphaComponent(isHovered ? 0.14 : 0).cgColor
        contentTintColor = NSColor.white.withAlphaComponent(isHovered ? 0.98 : 0.78)
    }
}

/// A non-editable title label that still lets the window be dragged from the
/// title area (the rest of the chrome does too).
final class TrackInfoLabel: NSTextField {
    override var mouseDownCanMoveWindow: Bool { true }
}

// MARK: - Always-visible title bar with hover-only transport controls

final class LyricsChromeView: NSView {
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onToggleBackground: (() -> Void)?
    var onTransport: ((TransportCommand) -> Void)?

    private let previousButton = ChromeIconButton(symbolName: "backward.end.fill", tooltip: "上一曲")
    private let playPauseButton = ChromeIconButton(symbolName: "playpause.fill", tooltip: "播放 / 暂停")
    private let nextButton = ChromeIconButton(symbolName: "forward.end.fill", tooltip: "下一曲")
    private let closeButton = TrafficLightButton(kind: .close)
    private let minimizeButton = TrafficLightButton(kind: .minimize)
    private let backgroundButton = TrafficLightButton(kind: .background)
    private let trackLabel = TrackInfoLabel(frame: .zero)

    private let trafficSize: CGFloat = 16
    private let trafficGap: CGFloat = 6
    private let transportSize: CGFloat = 28
    private let transportGap: CGFloat = 4
    private let horizontalInset: CGFloat = 14
    private let titleGap: CGFloat = 10

    private var trackTitle = ""
    private var trackArtist = ""
    private var isBackgroundHidden = false
    private var transportVisible = false
    private(set) var showsBackdrop = false

    private var transportButtons: [ChromeIconButton] {
        [previousButton, playPauseButton, nextButton]
    }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false

        previousButton.target = self
        previousButton.action = #selector(previousPressed)
        playPauseButton.target = self
        playPauseButton.action = #selector(playPausePressed)
        nextButton.target = self
        nextButton.action = #selector(nextPressed)
        closeButton.target = self
        closeButton.action = #selector(closePressed)
        minimizeButton.target = self
        minimizeButton.action = #selector(minimizePressed)
        backgroundButton.target = self
        backgroundButton.action = #selector(backgroundPressed)

        for button in [
            previousButton, playPauseButton, nextButton,
            closeButton, minimizeButton, backgroundButton,
        ] {
            addSubview(button)
        }

        trackLabel.isEditable = false
        trackLabel.isSelectable = false
        trackLabel.isBordered = false
        trackLabel.drawsBackground = false
        trackLabel.focusRingType = .none
        trackLabel.alignment = .left
        trackLabel.lineBreakMode = .byTruncatingTail
        trackLabel.maximumNumberOfLines = 1
        (trackLabel.cell as? NSTextFieldCell)?.truncatesLastVisibleLine = true
        addSubview(trackLabel)

        setTransportVisible(false, animated: false)
        updateTrackLabel()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func setTrack(title: String?, artist: String?) {
        let newTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let newArtist = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard newTitle != trackTitle || newArtist != trackArtist else { return }
        trackTitle = newTitle
        trackArtist = newArtist
        updateTrackLabel()
    }

    func setBackgroundHidden(_ hidden: Bool, animated: Bool = true) {
        guard hidden != isBackgroundHidden else { return }
        isBackgroundHidden = hidden
        backgroundButton.isBackgroundHidden = hidden
        updateTrackLabel()
        updateBackdrop()
        updateChromeVisibility(animated: animated)
    }

    func setTransportVisible(_ visible: Bool, animated: Bool) {
        guard visible != transportVisible || !animated else { return }
        transportVisible = visible
        let buttons = transportButtons

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = visible ? 0.16 : 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                for button in buttons {
                    button.animator().alphaValue = visible ? 1 : 0
                }
            }
        } else {
            for button in buttons {
                button.alphaValue = visible ? 1 : 0
            }
        }
        updateBackdrop()
        updateChromeVisibility(animated: animated)
    }

    private func updateBackdrop() {
        let shouldShow = isBackgroundHidden && transportVisible
        guard shouldShow != showsBackdrop else { return }
        showsBackdrop = shouldShow
        needsDisplay = true
    }

    /// With the glass background visible the title bar stays put forever. In
    /// the transparent "lyrics only" mode the whole bar (traffic lights, song
    /// info and controls) hides when the pointer leaves and comes back on
    /// hover, so the hidden background really leaves only lyrics on screen.
    private func updateChromeVisibility(animated: Bool) {
        let shouldShow = !isBackgroundHidden || transportVisible
        let target: CGFloat = shouldShow ? 1 : 0
        guard abs(alphaValue - target) > 0.001 else { return }
        DebugLog.log("chrome visibility -> \(target == 1 ? "visible" : "hidden")")

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.animator().alphaValue = target
            }
        } else {
            alphaValue = target
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // In the transparent mode the whole bar can fade out; don't let the
        // invisible traffic lights swallow clicks over the lyrics.
        guard alphaValue > 0.05 else { return nil }
        return super.hitTest(point)
    }

    private func updateTrackLabel() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byTruncatingTail

        var baseAttributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph]
        if isBackgroundHidden {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.82)
            shadow.shadowBlurRadius = 5
            shadow.shadowOffset = NSSize(width: 0, height: 1)
            baseAttributes[.shadow] = shadow
        }

        let result = NSMutableAttributedString()
        if trackTitle.isEmpty {
            let attributes = baseAttributes.merging([
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.42),
            ]) { _, new in new }
            result.append(NSAttributedString(string: "LyricFloat", attributes: attributes))
            trackLabel.toolTip = nil
        } else {
            var titleAttributes = baseAttributes
            titleAttributes[.font] = NSFont.systemFont(ofSize: 12, weight: .semibold)
            titleAttributes[.foregroundColor] = NSColor.white.withAlphaComponent(0.92)
            result.append(NSAttributedString(string: trackTitle, attributes: titleAttributes))

            if !trackArtist.isEmpty {
                var separatorAttributes = baseAttributes
                separatorAttributes[.font] = NSFont.systemFont(ofSize: 11.5, weight: .medium)
                separatorAttributes[.foregroundColor] = NSColor.white.withAlphaComponent(0.34)
                result.append(NSAttributedString(string: "  ·  ", attributes: separatorAttributes))

                var artistAttributes = baseAttributes
                artistAttributes[.font] = NSFont.systemFont(ofSize: 11, weight: .medium)
                artistAttributes[.foregroundColor] = NSColor.white.withAlphaComponent(0.58)
                result.append(NSAttributedString(string: trackArtist, attributes: artistAttributes))
            }
            trackLabel.toolTip = trackArtist.isEmpty ? trackTitle : "\(trackTitle) — \(trackArtist)"
        }

        trackLabel.attributedStringValue = result
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height

        let trafficY = (height - trafficSize) / 2
        var trafficX = horizontalInset
        for button in [closeButton, minimizeButton, backgroundButton] {
            button.frame = NSRect(x: trafficX, y: trafficY, width: trafficSize, height: trafficSize)
            trafficX += trafficSize + trafficGap
        }

        let titleX = trafficX + titleGap
        let transportWidth = transportSize * 3 + transportGap * 2
        let transportX = (width - transportWidth) / 2
        let titleWidth = max(0, transportX - titleGap - titleX)
        trackLabel.frame = NSRect(
            x: titleX,
            y: (height - 18) / 2,
            width: titleWidth,
            height: 18
        )

        let transportY = (height - transportSize) / 2
        previousButton.frame = NSRect(x: transportX, y: transportY, width: transportSize, height: transportSize)
        playPauseButton.frame = NSRect(
            x: transportX + transportSize + transportGap,
            y: transportY,
            width: transportSize,
            height: transportSize
        )
        nextButton.frame = NSRect(
            x: transportX + (transportSize + transportGap) * 2,
            y: transportY,
            width: transportSize,
            height: transportSize
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        guard showsBackdrop else { return }
        let backdropRect = bounds.insetBy(dx: 8, dy: 3)
        let path = NSBezierPath(
            roundedRect: backdropRect,
            xRadius: backdropRect.height / 2,
            yRadius: backdropRect.height / 2
        )
        NSColor(calibratedWhite: 0.03, alpha: 0.58).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.10).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    @objc private func previousPressed() { onTransport?(.previous) }
    @objc private func playPausePressed() { onTransport?(.playPause) }
    @objc private func nextPressed() { onTransport?(.next) }
    @objc private func backgroundPressed() { onToggleBackground?() }
    @objc private func closePressed() { onClose?() }
    @objc private func minimizePressed() { onMinimize?() }
}
