import AppKit

/// NSVisualEffectView reports itself as opaque; this subclass lets the window
/// keep "drag anywhere" behaviour over the blurred background.
final class DraggingVisualEffectView: NSVisualEffectView {
    override var mouseDownCanMoveWindow: Bool { true }
}

/// Owns the floating, borderless, non-activating panel, its persistent title
/// bar, hover-only transport controls, background transparency and persistence.
@MainActor
final class LyricsPanelController: NSObject, NSWindowDelegate {
    var onTransport: ((TransportCommand) -> Void)?

    private let panel: NSPanel
    private let rootView = HoverPanelView()
    private let effectView = DraggingVisualEffectView()
    private let lyricsView = LyricsView()
    private let chromeView = LyricsChromeView()
    private let defaults = UserDefaults.standard

    private let panelWidth: CGFloat
    private let chromeHeight: CGFloat = 40

    private var transportVisible = false
    private var pendingTransportHide: DispatchWorkItem?
    private var isBackgroundHidden = false

    private let originXKey = "panel.origin.x"
    private let originYKey = "panel.origin.y"

    override init() {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let initialWidth = min(640, max(360, visible.width - 80))
        panelWidth = initialWidth

        let initialOrigin = NSPoint(
            x: visible.midX - initialWidth / 2,
            y: visible.minY + 96
        )
        let initialFrame = NSRect(
            x: initialOrigin.x,
            y: initialOrigin.y,
            width: initialWidth,
            height: 100
        )

        panel = NSPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        super.init()

        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.isExcludedFromWindowsMenu = true
        panel.titleVisibility = .hidden
        panel.animationBehavior = .utilityWindow
        panel.delegate = self

        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 24
        effectView.layer?.cornerCurve = .continuous
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 1
        effectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor

        panel.contentView = rootView
        for subview in [effectView, lyricsView, chromeView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            rootView.addSubview(subview)
        }

        NSLayoutConstraint.activate([
            effectView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            effectView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            effectView.topAnchor.constraint(equalTo: rootView.topAnchor),
            effectView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            lyricsView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            lyricsView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            lyricsView.topAnchor.constraint(equalTo: rootView.topAnchor),
            lyricsView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            chromeView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            chromeView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            chromeView.topAnchor.constraint(equalTo: rootView.topAnchor),
            chromeView.heightAnchor.constraint(equalToConstant: chromeHeight),
        ])

        // The top bar is permanent, so its 40pt is reserved forever. Hovering
        // only fades the transport controls in or out; the window never grows
        // or shrinks because of the mouse.
        lyricsView.topChromeHeight = chromeHeight

        wireActions()
        isBackgroundHidden = defaults.bool(forKey: PreferenceKey.backgroundHidden)
        applyBackgroundState(persist: false)

        let startOrigin: NSPoint
        if let savedX = number(forKey: originXKey), let savedY = number(forKey: originYKey) {
            startOrigin = NSPoint(x: savedX, y: savedY)
        } else {
            startOrigin = initialOrigin
        }
        panel.setFrameOrigin(clamped(origin: startOrigin, height: panel.frame.height))
        DebugLog.log("panel init: saved=\(startOrigin) -> \(panel.frame)")
    }

    private func wireActions() {
        rootView.onHoverChange = { [weak self] inside in
            self?.hoverChanged(inside)
        }
        chromeView.onClose = { [weak self] in self?.closeButtonPressed() }
        chromeView.onMinimize = { [weak self] in self?.minimizeButtonPressed() }
        chromeView.onToggleBackground = { [weak self] in self?.toggleBackgroundHidden() }
        chromeView.onTransport = { [weak self] command in self?.onTransport?(command) }
    }

    // MARK: - Visibility

    func show() {
        // Deminiaturizing a panel is synchronous; then re-flow in case lyrics
        // changed while the window was in the Dock.
        if panel.isMiniaturized {
            panel.deminiaturize(nil)
        }
        hideTransportImmediately()
        lyricsView.cancelAnimations()
        resizeHeight()
        panel.orderFrontRegardless()
    }

    func hide() {
        hideTransportImmediately()
        panel.orderOut(nil)
    }

    var isVisible: Bool { panel.isVisible }

    // MARK: - Content

    func update(model: LyricsPanelModel) {
        guard lyricsView.model != model else { return }

        lyricsView.model = model
        lyricsView.needsDisplay = true
        chromeView.setTrack(title: model.trackTitle, artist: model.trackArtist)

        // The window is in the Dock; defer the resize until deminiaturize.
        if panel.isMiniaturized { return }
        resizeHeight()
    }

    /// Keeps the bottom-left anchor (line changes), optionally pinning the top
    /// edge instead (background toggles, so lyrics stay at the same screen Y).
    private func resizeHeight(keepingTop top: CGFloat? = nil) {
        guard !panel.isMiniaturized else { return }
        let newHeight = lyricsView.requiredHeight(forWidth: panelWidth)
        guard abs(newHeight - panel.frame.height) > 0.5 else { return }

        var frame = panel.frame
        frame.size.height = newHeight
        if let top {
            frame.origin.y = top - newHeight
        }

        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame,
           frame.maxY > visible.maxY - 12 {
            frame.origin.y = max(visible.minY + 12, visible.maxY - 12 - newHeight)
        }

        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        persistOrigin()
        DebugLog.log("resize -> \(panel.frame)")
    }

    // MARK: - Hover-only transport controls

    private func hoverChanged(_ inside: Bool) {
        pendingTransportHide?.cancel()
        pendingTransportHide = nil

        if inside {
            showTransport()
        } else {
            let item = DispatchWorkItem { [weak self] in
                self?.hideTransport()
            }
            pendingTransportHide = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: item)
        }
    }

    /// Development helper for `LYRICFLOAT_DEBUG_HOVER=1` (used to verify the
    /// hover controls without literal mouse input).
    func debugSetHover(_ inside: Bool) {
        hoverChanged(inside)
    }

    func debugPerformAction(_ name: String) {
        switch name {
        case "hover": debugSetHover(true)
        case "unhover": debugSetHover(false)
        case "background": toggleBackgroundHidden()
        case "minimize": minimizeButtonPressed()
        case "close": closeButtonPressed()
        default: break
        }
    }

    private func showTransport() {
        guard !transportVisible else { return }
        transportVisible = true
        chromeView.setTransportVisible(true, animated: true)
        DebugLog.log("transport controls shown")
    }

    private func hideTransport() {
        pendingTransportHide = nil
        guard transportVisible else { return }
        transportVisible = false
        chromeView.setTransportVisible(false, animated: true)
        DebugLog.log("transport controls hidden")
    }

    private func hideTransportImmediately() {
        pendingTransportHide?.cancel()
        pendingTransportHide = nil
        transportVisible = false
        chromeView.setTransportVisible(false, animated: false)
    }

    // MARK: - Chrome buttons

    private func closeButtonPressed() {
        defaults.set(false, forKey: PreferenceKey.panelVisible)
        hide()
    }

    private func minimizeButtonPressed() {
        defaults.set(false, forKey: PreferenceKey.panelVisible)
        hideTransportImmediately()
        panel.miniaturize(nil)
    }

    // MARK: - Background transparency (the green traffic light)

    func toggleBackgroundHidden() {
        let oldTop = panel.frame.maxY
        isBackgroundHidden.toggle()
        applyBackgroundState(persist: true)
        resizeHeight(keepingTop: oldTop)
        panel.invalidateShadow()
        lyricsView.needsDisplay = true
        DebugLog.log("background hidden=\(isBackgroundHidden)")
    }

    private func applyBackgroundState(persist: Bool) {
        effectView.isHidden = isBackgroundHidden
        panel.hasShadow = !isBackgroundHidden

        // With no glass behind it, text gets a subtle shadow and the source
        // label is hidden so only the lyrics remain (the top bar stays).
        lyricsView.usesTextShadow = isBackgroundHidden
        lyricsView.showsSourceLabel = !isBackgroundHidden
        chromeView.setBackgroundHidden(isBackgroundHidden, animated: persist)

        if persist {
            defaults.set(isBackgroundHidden, forKey: PreferenceKey.backgroundHidden)
        }
    }

    // MARK: - Settings

    func setClickThrough(_ enabled: Bool) {
        panel.ignoresMouseEvents = enabled
        if enabled {
            hideTransportImmediately()
        }
    }

    func resetPosition() {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = NSPoint(
            x: visible.midX - panel.frame.width / 2,
            y: visible.minY + 96
        )
        panel.setFrameOrigin(clamped(origin: origin, height: panel.frame.height))
        persistOrigin()
        DebugLog.log("resetPosition -> \(panel.frame)")
    }

    func screenConfigurationChanged() {
        let origin = clamped(origin: panel.frame.origin, height: panel.frame.height)
        DebugLog.log("screenConfigurationChanged: \(panel.frame.origin) -> \(origin)")
        if origin != panel.frame.origin {
            panel.setFrameOrigin(origin)
            persistOrigin()
        }
    }

    // MARK: - Position persistence

    private func number(forKey key: String) -> Double? {
        (defaults.object(forKey: key) as? NSNumber)?.doubleValue
    }

    private func persistOrigin() {
        defaults.set(Double(panel.frame.origin.x), forKey: originXKey)
        defaults.set(Double(panel.frame.origin.y), forKey: originYKey)
    }

    private func clamped(origin: NSPoint, height: CGFloat) -> NSPoint {
        let effectiveHeight = max(height, 88)
        let proposed = NSRect(
            x: origin.x,
            y: origin.y,
            width: panelWidth,
            height: effectiveHeight
        )
        let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(proposed) })
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return origin }

        var x = min(max(origin.x, visible.minX + 12), visible.maxX - panelWidth - 12)
        var y = min(max(origin.y, visible.minY + 12), visible.maxY - effectiveHeight - 12)
        x = max(visible.minX + 12, x)
        y = max(visible.minY + 12, y)
        return NSPoint(x: x, y: y)
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        DebugLog.log("windowDidMove -> \(panel.frame) stack:\n" + Thread.callStackSymbols.prefix(12).joined(separator: "\n"))
        persistOrigin()
    }
}
