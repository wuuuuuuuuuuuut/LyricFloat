import AppKit
import QuartzCore

struct LyricsPanelModel: Equatable {
    enum Content: Equatable {
        case lyrics(
            previous: String?,
            current: String?,
            next: String?,
            source: String?,
            index: Int
        )
        case message(title: String, detail: String?)
    }

    let content: Content
    let trackTitle: String?
    let trackArtist: String?

    init(
        content: Content,
        trackTitle: String? = nil,
        trackArtist: String? = nil
    ) {
        self.content = content
        self.trackTitle = trackTitle
        self.trackArtist = trackArtist
    }
}

/// Draws the panel text directly. Using one custom view (instead of a stack of
/// labels) keeps measurement and layout trivial and lets us interpolate between
/// two line layouts during a line change (the smooth "scroll" transition).
final class LyricsView: NSView {
    var model: LyricsPanelModel? {
        didSet { handleModelChange(from: oldValue, to: model) }
    }

    /// Space reserved above the lyrics for the hover chrome. The controller
    /// expands/shrinks the window by the same amount, so lyrics stay put.
    var topChromeHeight: CGFloat = 0 {
        didSet {
            guard topChromeHeight != oldValue else { return }
            cancelTransition()
            needsDisplay = true
        }
    }

    var showsSourceLabel = true {
        didSet {
            guard showsSourceLabel != oldValue else { return }
            cancelTransition()
            needsDisplay = true
        }
    }

    var usesTextShadow = false {
        didSet {
            guard usesTextShadow != oldValue else { return }
            cancelTransition()
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { true }

    private let horizontalInset: CGFloat = 36
    private let verticalInset: CGFloat = 20
    private let gap: CGFloat = 10
    private let minimumHeight: CGFloat = 88

    // MARK: Animation state

    private struct PendingTransition {
        let oldModel: LyricsPanelModel
        let oldWidth: CGFloat
        let oldHeight: CGFloat
        let oldTopChromeHeight: CGFloat
        let oldShowsSource: Bool
        let oldUsesTextShadow: Bool
    }

    private struct TransitionPair {
        let from: VisualPiece
        let to: VisualPiece
        let text: String
    }

    private struct ActiveTransition {
        let pairs: [TransitionPair]
        let startTime: CFTimeInterval
        let duration: CFTimeInterval
    }

    private var pendingTransition: PendingTransition?
    private var activeTransition: ActiveTransition?
    private var animationTimer: Timer?

    // MARK: Styles + layout primitives

    private struct PieceStyle {
        let fontSize: CGFloat
        let weightValue: CGFloat
        let alpha: CGFloat
        let lineSpacing: CGFloat

        init(fontSize: CGFloat, weight: NSFont.Weight, alpha: CGFloat, lineSpacing: CGFloat) {
            self.fontSize = fontSize
            self.weightValue = weight.rawValue
            self.alpha = alpha
            self.lineSpacing = lineSpacing
        }

        var weight: NSFont.Weight { NSFont.Weight(rawValue: weightValue) }
    }

    private enum Styles {
        static let previous = PieceStyle(fontSize: 19, weight: .medium, alpha: 0.43, lineSpacing: 2)
        static let current = PieceStyle(fontSize: 29, weight: .semibold, alpha: 0.98, lineSpacing: 4)
        static let next = PieceStyle(fontSize: 19, weight: .medium, alpha: 0.58, lineSpacing: 2)
        static let source = PieceStyle(fontSize: 11, weight: .medium, alpha: 0.30, lineSpacing: 0)
        static let messageTitle = PieceStyle(fontSize: 21, weight: .semibold, alpha: 0.94, lineSpacing: 2)
        static let messageDetail = PieceStyle(fontSize: 13, weight: .regular, alpha: 0.58, lineSpacing: 2)
    }

    private enum PieceKey: Hashable {
        case line(Int)
        case source
        case message(Int)
    }

    private struct PieceSpec {
        let key: PieceKey
        let text: String
        let style: PieceStyle
    }

    private struct VisualPiece {
        let key: PieceKey
        let text: String
        let fontSize: CGFloat
        let weightValue: CGFloat
        let alpha: CGFloat
        let lineSpacing: CGFloat
        let top: CGFloat
        let height: CGFloat

        var centerY: CGFloat { top + height / 2 }
    }

    // MARK: - Model changes

    private func handleModelChange(from oldModel: LyricsPanelModel?, to newModel: LyricsPanelModel?) {
        cancelTransition()

        if let oldModel, let newModel,
           case .lyrics(_, _, _, _, let oldIndex) = oldModel.content,
           case .lyrics(_, _, _, _, let newIndex) = newModel.content,
           abs(newIndex - oldIndex) == 1 {
            pendingTransition = PendingTransition(
                oldModel: oldModel,
                oldWidth: bounds.width,
                oldHeight: bounds.height,
                oldTopChromeHeight: topChromeHeight,
                oldShowsSource: showsSourceLabel,
                oldUsesTextShadow: usesTextShadow
            )
        }
        needsDisplay = true
    }

    private func cancelTransition() {
        animationTimer?.invalidate()
        animationTimer = nil
        activeTransition = nil
        pendingTransition = nil
    }

    /// Jump straight to the current model (used after deminiaturizing).
    func cancelAnimations() {
        cancelTransition()
        needsDisplay = true
    }

    deinit {
        animationTimer?.invalidate()
    }

    // MARK: - Height / layout

    private func specs(for model: LyricsPanelModel?) -> [PieceSpec] {
        guard let content = model?.content else { return [] }

        switch content {
        case .lyrics(let previous, let current, let next, let source, let index):
            var pieces: [PieceSpec] = []
            if let previous, !previous.isEmpty {
                pieces.append(PieceSpec(key: .line(index - 1), text: previous, style: Styles.previous))
            }
            if let current, !current.isEmpty {
                pieces.append(PieceSpec(key: .line(index), text: current, style: Styles.current))
            }
            if let next, !next.isEmpty {
                pieces.append(PieceSpec(key: .line(index + 1), text: next, style: Styles.next))
            }
            if showsSourceLabel, let source, !source.isEmpty {
                pieces.append(PieceSpec(key: .source, text: "来源 · \(source)", style: Styles.source))
            }
            return pieces

        case .message(let title, let detail):
            var pieces = [PieceSpec(key: .message(0), text: title, style: Styles.messageTitle)]
            if let detail, !detail.isEmpty {
                pieces.append(PieceSpec(key: .message(1), text: detail, style: Styles.messageDetail))
            }
            return pieces
        }
    }

    func requiredHeight(forWidth width: CGFloat) -> CGFloat {
        let pieces = specs(for: model)
        let textWidth = max(1, width - horizontalInset * 2)
        var total: CGFloat = 0

        for (index, piece) in pieces.enumerated() {
            total += measuredHeight(
                text: piece.text,
                fontSize: piece.style.fontSize,
                weightValue: piece.style.weightValue,
                lineSpacing: piece.style.lineSpacing,
                width: textWidth
            )
            if index < pieces.count - 1 { total += gap }
        }

        let minimum = topChromeHeight + minimumHeight
        return max(minimum, ceil(topChromeHeight + verticalInset * 2 + total))
    }

    /// Lays out a model in the current view state (chrome reserve, source label,
    /// shadow) with a given viewport. Returns one positioned piece per visible
    /// text element.
    private func layoutPieces(for model: LyricsPanelModel?, viewWidth: CGFloat, viewHeight: CGFloat) -> [VisualPiece] {
        let specs = specs(for: model)
        guard !specs.isEmpty else { return [] }

        let textWidth = max(1, viewWidth - horizontalInset * 2)
        let heights = specs.map { piece in
            measuredHeight(
                text: piece.text,
                fontSize: piece.style.fontSize,
                weightValue: piece.style.weightValue,
                lineSpacing: piece.style.lineSpacing,
                width: textWidth
            )
        }
        let total = heights.reduce(0, +) + gap * CGFloat(max(0, specs.count - 1))
        let availableHeight = viewHeight - topChromeHeight
        var y = topChromeHeight + max(verticalInset, (availableHeight - total) / 2)

        var result: [VisualPiece] = []
        for (index, piece) in specs.enumerated() {
            result.append(VisualPiece(
                key: piece.key,
                text: piece.text,
                fontSize: piece.style.fontSize,
                weightValue: piece.style.weightValue,
                alpha: piece.style.alpha,
                lineSpacing: piece.style.lineSpacing,
                top: y,
                height: heights[index]
            ))
            y += heights[index] + gap
        }
        return result
    }

    // MARK: - Drawing

    private func font(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = system.fontDescriptor.withDesign(.rounded),
           let rounded = NSFont(descriptor: descriptor, size: size) {
            return rounded
        }
        return system
    }

    private func attributes(
        fontSize: CGFloat,
        weightValue: CGFloat,
        alpha: CGFloat,
        lineSpacing: CGFloat
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = lineSpacing

        var attributes: [NSAttributedString.Key: Any] = [
            .font: font(size: fontSize, weight: NSFont.Weight(rawValue: weightValue)),
            .foregroundColor: NSColor.white.withAlphaComponent(alpha),
            .paragraphStyle: paragraph,
        ]

        if usesTextShadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.82)
            shadow.shadowBlurRadius = 6
            shadow.shadowOffset = NSSize(width: 0, height: 1)
            attributes[.shadow] = shadow
        }
        return attributes
    }

    private func measuredHeight(
        text: String,
        fontSize: CGFloat,
        weightValue: CGFloat,
        lineSpacing: CGFloat,
        width: CGFloat
    ) -> CGFloat {
        let attributed = NSAttributedString(
            string: text,
            attributes: attributes(
                fontSize: fontSize,
                weightValue: weightValue,
                alpha: 1,
                lineSpacing: lineSpacing
            )
        )
        let bounds = attributed.boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        return ceil(bounds.height) + 2 + (usesTextShadow ? 4 : 0)
    }

    private func drawPiece(
        text: String,
        fontSize: CGFloat,
        weightValue: CGFloat,
        alpha: CGFloat,
        lineSpacing: CGFloat,
        top: CGFloat,
        height: CGFloat,
        textWidth: CGFloat
    ) {
        let attributed = NSAttributedString(
            string: text,
            attributes: attributes(
                fontSize: fontSize,
                weightValue: weightValue,
                alpha: alpha,
                lineSpacing: lineSpacing
            )
        )
        let rect = NSRect(x: horizontalInset, y: top, width: textWidth, height: height)
        attributed.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    override func draw(_ dirtyRect: NSRect) {
        preparePendingTransitionIfNeeded()

        if let transition = activeTransition {
            let raw = (CACurrentMediaTime() - transition.startTime) / transition.duration
            if raw < 1 {
                drawTransition(transition, progress: Self.easeInOutCubic(CGFloat(max(0, raw))))
                return
            }
            activeTransition = nil
            stopAnimationTimer()
        }

        let pieces = layoutPieces(for: model, viewWidth: bounds.width, viewHeight: bounds.height)
        let textWidth = max(1, bounds.width - horizontalInset * 2)
        for piece in pieces {
            drawPiece(
                text: piece.text,
                fontSize: piece.fontSize,
                weightValue: piece.weightValue,
                alpha: piece.alpha,
                lineSpacing: piece.lineSpacing,
                top: piece.top,
                height: piece.height,
                textWidth: textWidth
            )
        }
    }

    // MARK: - Scroll transition

    private static func easeInOutCubic(_ t: CGFloat) -> CGFloat {
        if t < 0.5 {
            return 4 * t * t * t
        }
        let shifted = -2 * t + 2
        return 1 - (shifted * shifted * shifted) / 2
    }

    private func preparePendingTransitionIfNeeded() {
        guard let pending = pendingTransition else { return }
        pendingTransition = nil

        guard let currentModel = model,
              pending.oldWidth == bounds.width,
              pending.oldTopChromeHeight == topChromeHeight,
              pending.oldShowsSource == showsSourceLabel,
              pending.oldUsesTextShadow == usesTextShadow,
              bounds.width > 0,
              bounds.height > 0,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            return
        }

        let oldPieces = layoutPieces(
            for: pending.oldModel,
            viewWidth: pending.oldWidth,
            viewHeight: pending.oldHeight
        )
        let newPieces = layoutPieces(
            for: currentModel,
            viewWidth: bounds.width,
            viewHeight: bounds.height
        )
        guard !oldPieces.isEmpty, !newPieces.isEmpty else { return }

        // The window was resized (top-anchored around the bottom edge) before
        // this draw. Move the old layout into the new viewport so its screen
        // position matches what the user just saw.
        let shift = bounds.height - pending.oldHeight
        let shiftedOld = oldPieces.map { piece in
            VisualPiece(
                key: piece.key,
                text: piece.text,
                fontSize: piece.fontSize,
                weightValue: piece.weightValue,
                alpha: piece.alpha,
                lineSpacing: piece.lineSpacing,
                top: piece.top + shift,
                height: piece.height
            )
        }

        guard let pairs = Self.makeTransitionPairs(old: shiftedOld, new: newPieces) else { return }
        activeTransition = ActiveTransition(
            pairs: pairs,
            startTime: CACurrentMediaTime(),
            duration: 0.42
        )
        DebugLog.log("scroll transition: \(pairs.count) pairs, old=\(pending.oldHeight), new=\(bounds.height)")
        startAnimationTimer()
    }

    private static func makeTransitionPairs(
        old: [VisualPiece],
        new: [VisualPiece]
    ) -> [TransitionPair]? {
        let oldMap = Dictionary(uniqueKeysWithValues: old.map { ($0.key, $0) })
        let newMap = Dictionary(uniqueKeysWithValues: new.map { ($0.key, $0) })

        let oldLineKeys = old.compactMap { piece -> Int? in
            if case .line(let index) = piece.key { return index }
            return nil
        }
        let newLineKeys = new.compactMap { piece -> Int? in
            if case .line(let index) = piece.key { return index }
            return nil
        }

        let oldTop = old.map(\.top).min() ?? 0
        let oldBottom = old.map { $0.top + $0.height }.max() ?? 0
        let newTop = new.map(\.top).min() ?? 0
        let newBottom = new.map { $0.top + $0.height }.max() ?? 0

        let allKeys = Set(oldMap.keys).union(Set(newMap.keys))
        var pairs: [TransitionPair] = []

        for key in allKeys.sorted(by: { Self.sortOrder($0) < Self.sortOrder($1) }) {
            switch (oldMap[key], newMap[key]) {
            case let (oldPiece?, newPiece?):
                pairs.append(TransitionPair(from: oldPiece, to: newPiece, text: newPiece.text))

            case let (nil, newPiece?):
                // A line entering the viewport: start just outside the old
                // layout and fade in while sliding to its final slot.
                let startsAbove = Self.isAbove(key, lineKeys: oldLineKeys)
                let startTop = startsAbove
                    ? oldTop - 10 - newPiece.height
                    : oldBottom + 10
                let from = VisualPiece(
                    key: newPiece.key,
                    text: newPiece.text,
                    fontSize: newPiece.fontSize,
                    weightValue: newPiece.weightValue,
                    alpha: 0,
                    lineSpacing: newPiece.lineSpacing,
                    top: startTop,
                    height: newPiece.height
                )
                pairs.append(TransitionPair(from: from, to: newPiece, text: newPiece.text))

            case let (oldPiece?, nil):
                // A line leaving the viewport: slide just outside the new
                // layout while fading out.
                let endsAbove = Self.isAbove(key, lineKeys: newLineKeys)
                let endTop = endsAbove
                    ? newTop - 10 - oldPiece.height
                    : newBottom + 10
                let to = VisualPiece(
                    key: oldPiece.key,
                    text: oldPiece.text,
                    fontSize: oldPiece.fontSize,
                    weightValue: oldPiece.weightValue,
                    alpha: 0,
                    lineSpacing: oldPiece.lineSpacing,
                    top: endTop,
                    height: oldPiece.height
                )
                pairs.append(TransitionPair(from: oldPiece, to: to, text: oldPiece.text))

            case (nil, nil):
                break
            }
        }

        return pairs.isEmpty ? nil : pairs
    }

    private static func sortOrder(_ key: PieceKey) -> Int {
        switch key {
        case .line(let index): return index
        case .source: return Int.max - 1
        case .message(let index): return index
        }
    }

    private static func isAbove(_ key: PieceKey, lineKeys: [Int]) -> Bool {
        switch key {
        case .line(let index):
            if let minimum = lineKeys.min(), index < minimum { return true }
            if let maximum = lineKeys.max(), index > maximum { return false }
            return true
        case .source:
            return false
        case .message:
            return true
        }
    }

    private func drawTransition(_ transition: ActiveTransition, progress: CGFloat) {
        let textWidth = max(1, bounds.width - horizontalInset * 2)

        for pair in transition.pairs {
            let from = pair.from
            let to = pair.to

            let centerY = from.centerY + (to.centerY - from.centerY) * progress
            let fontSize = from.fontSize + (to.fontSize - from.fontSize) * progress
            let weightValue = from.weightValue + (to.weightValue - from.weightValue) * progress
            let alpha = from.alpha + (to.alpha - from.alpha) * progress
            let lineSpacing = from.lineSpacing + (to.lineSpacing - from.lineSpacing) * progress

            let height = measuredHeight(
                text: pair.text,
                fontSize: fontSize,
                weightValue: weightValue,
                lineSpacing: lineSpacing,
                width: textWidth
            )
            drawPiece(
                text: pair.text,
                fontSize: fontSize,
                weightValue: weightValue,
                alpha: alpha,
                lineSpacing: lineSpacing,
                top: centerY - height / 2,
                height: height,
                textWidth: textWidth
            )
        }
    }

    private func startAnimationTimer() {
        stopAnimationTimer()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self, let transition = self.activeTransition else { return }
            if CACurrentMediaTime() - transition.startTime >= transition.duration {
                self.activeTransition = nil
                self.stopAnimationTimer()
            }
            self.needsDisplay = true
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    private func stopAnimationTimer() {
        animationTimer?.invalidate()
        animationTimer = nil
    }
}
