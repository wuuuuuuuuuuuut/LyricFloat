import AppKit
import LyricCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var panelController: LyricsPanelController!
    private var engine: LyricsEngine!

    private var toggleItem: NSMenuItem!
    private var clickThroughItem: NSMenuItem!
    private var backgroundItem: NSMenuItem!
    private var activityToken: NSObjectProtocol?

    private let defaults = UserDefaults.standard

    private var isDemo: Bool { CommandLine.arguments.contains("--demo") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [
            PreferenceKey.panelVisible: true,
            PreferenceKey.clickThrough: false,
            PreferenceKey.backgroundHidden: false,
        ])

        // Keep polling on time instead of letting App Nap slow the lyrics down.
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .automaticTerminationDisabled, .suddenTerminationDisabled],
            reason: "Keep Apple Music lyrics in sync"
        )

        panelController = LyricsPanelController()
        panelController.setClickThrough(defaults.bool(forKey: PreferenceKey.clickThrough))
        panelController.onTransport = { [weak self] command in
            guard let self, !self.isDemo else { return }
            MusicTransport.perform(command)
        }
        setupStatusItem()

        let source: PlaybackSource = isDemo ? DemoPlaybackSource() : MusicPlaybackSource()
        let provider: LyricsProviding = isDemo ? DemoLyricsProvider() : LyricsStore()
        engine = LyricsEngine(panel: panelController, source: source, provider: provider)
        engine.start()
        applyDebugOverridesIfNeeded()

        if defaults.bool(forKey: PreferenceKey.panelVisible) {
            panelController.show()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    private func applyDebugOverridesIfNeeded() {
        let environment = ProcessInfo.processInfo.environment
        if environment["LYRICFLOAT_DEBUG_HOVER"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.panelController.debugSetHover(true)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
                self?.panelController.debugSetHover(false)
            }
        }
        if environment["LYRICFLOAT_DEBUG_BACKGROUND"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.panelController.toggleBackgroundHidden()
            }
        }

        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--debug-action"), index + 1 < arguments.count {
            let action = arguments[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.panelController.debugPerformAction(action)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine?.stop()
        if let activityToken {
            ProcessInfo.processInfo.endActivity(activityToken)
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // MARK: - Menu bar item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "music.note.list", accessibilityDescription: "LyricFloat")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "LyricFloat 桌面歌词"
        }

        let menu = NSMenu()
        menu.delegate = self

        toggleItem = NSMenuItem(
            title: "隐藏桌面歌词",
            action: #selector(togglePanelVisible),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let refreshItem = NSMenuItem(
            title: "重新匹配歌词",
            action: #selector(refreshLyrics),
            keyEquivalent: ""
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        let openMusicItem = NSMenuItem(
            title: "打开 Apple Music",
            action: #selector(openMusic),
            keyEquivalent: ""
        )
        openMusicItem.target = self
        menu.addItem(openMusicItem)

        menu.addItem(.separator())

        clickThroughItem = NSMenuItem(
            title: "鼠标穿透（锁定位置）",
            action: #selector(toggleClickThrough),
            keyEquivalent: ""
        )
        clickThroughItem.target = self
        menu.addItem(clickThroughItem)

        let resetItem = NSMenuItem(
            title: "重置窗口位置",
            action: #selector(resetPanelPosition),
            keyEquivalent: ""
        )
        resetItem.target = self
        menu.addItem(resetItem)

        backgroundItem = NSMenuItem(
            title: "隐藏背景（仅歌词）",
            action: #selector(toggleBackgroundHidden),
            keyEquivalent: ""
        )
        backgroundItem.target = self
        menu.addItem(backgroundItem)

        menu.addItem(.separator())

        let sourceItem = NSMenuItem(
            title: "歌词来源：网易云（含 AMLL）→ LRCLIB → QQ 音乐",
            action: nil,
            keyEquivalent: ""
        )
        sourceItem.isEnabled = false
        menu.addItem(sourceItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出 LyricFloat",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        toggleItem.title = defaults.bool(forKey: PreferenceKey.panelVisible) ? "隐藏桌面歌词" : "显示桌面歌词"
        clickThroughItem.state = defaults.bool(forKey: PreferenceKey.clickThrough) ? .on : .off
        backgroundItem.state = defaults.bool(forKey: PreferenceKey.backgroundHidden) ? .on : .off
    }

    // MARK: - Actions

    @objc private func togglePanelVisible() {
        let visible = !defaults.bool(forKey: PreferenceKey.panelVisible)
        defaults.set(visible, forKey: PreferenceKey.panelVisible)
        if visible {
            panelController.show()
        } else {
            panelController.hide()
        }
    }

    @objc private func refreshLyrics() {
        engine.refreshCurrentTrack()
    }

    @objc private func toggleClickThrough() {
        let enabled = !defaults.bool(forKey: PreferenceKey.clickThrough)
        defaults.set(enabled, forKey: PreferenceKey.clickThrough)
        panelController.setClickThrough(enabled)
    }

    @objc private func toggleBackgroundHidden() {
        panelController.toggleBackgroundHidden()
    }

    @objc private func resetPanelPosition() {
        panelController.resetPosition()
    }

    @objc private func openMusic() {
        let url = URL(fileURLWithPath: "/System/Applications/Music.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func screenParametersChanged() {
        DebugLog.log("didChangeScreenParameters notification")
        panelController.screenConfigurationChanged()
    }
}
