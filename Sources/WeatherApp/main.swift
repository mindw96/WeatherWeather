import AppKit
import AppIntents
import Combine
import SwiftUI
import WeatherCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let preferences: Preferences
    var overlays: OverlayController?
    var statusItem: NSStatusItem?
    var settingsWindow: NSWindow?
    var subscriptions: Set<AnyCancellable> = []
    private let validationSuiteName: String?
    // Validation must not contact the update server or change the user's Sparkle preferences.
    lazy var updater = AppUpdater(enabled: validationSuiteName == nil)
    @MainActor lazy var weather = LiveWeatherService(networkEnabled: validationSuiteName == nil,
                                                    defaults: validationSuiteName == nil ? .standard : nil) { [weak self] mode in
        self?.preferences.mode = mode
    }
    @MainActor lazy var actions = WeatherActions(preferences: preferences, weather: weather,
                                               systemActivities: validationSuiteName == nil)
    private var invokedBySystem = false
    private var ready = false
    lazy var login = LoginItemService(available: validationSuiteName == nil)
    let shortcuts = GlobalShortcutService()

    override init() {
        let validating = CommandLine.arguments.contains("--smoke-test") || CommandLine.arguments.contains("--render-previews")
            || CommandLine.arguments.contains("--validate-focus")
            || CommandLine.arguments.contains("--validate-snowman")
            || CommandLine.arguments.contains("--validate-features")
            || CommandLine.arguments.contains("--validate-weather-service")
            || CommandLine.arguments.contains("--validate-store-weather")
            || CommandLine.arguments.contains("--store-screenshots")
        let suiteName = validating ? "org.windowweather.validation.\(UUID().uuidString)" : nil
        validationSuiteName = suiteName
        let defaults = suiteName.map { UserDefaults(suiteName: $0)! } ?? .standard
        preferences = Preferences(defaults: defaults)
        super.init()
    }

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
#if APP_STORE
        for flag in ["--validate-store-weather", "--store-screenshots"] {
            if let index = CommandLine.arguments.firstIndex(of: flag), CommandLine.arguments.count > index + 1 {
                Task { @MainActor in
                    if flag == "--store-screenshots" {
                        await StoreValidation.screenshots(to: CommandLine.arguments[index + 1], delegate: self)
                    } else {
                        await StoreValidation.liveWeather(to: CommandLine.arguments[index + 1])
                    }
                    NSApp.terminate(nil)
                }
                return
            }
        }
#endif
        if let index = CommandLine.arguments.firstIndex(of: "--validate-weather-service"), CommandLine.arguments.count > index + 1 {
            Task { @MainActor in
                await LiveWeatherValidation.run(to: CommandLine.arguments[index + 1])
                NSApp.terminate(nil)
            }
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--validate-features"), CommandLine.arguments.count > index + 1 {
            FeatureValidation.run(to: CommandLine.arguments[index + 1])
            NSApp.terminate(nil)
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--validate-snowman"), CommandLine.arguments.count > index + 1 {
            SnowmanValidation.run(to: CommandLine.arguments[index + 1])
            NSApp.terminate(nil)
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--validate-focus"), CommandLine.arguments.count > index + 1 {
            FocusedWindowValidation.run(to: CommandLine.arguments[index + 1])
            NSApp.terminate(nil)
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--smoke-test"), CommandLine.arguments.count > index + 1,
           Validation.blockGUIValidationIfNeeded(output: CommandLine.arguments[index + 1]) {
            NSApp.terminate(nil)
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--render-previews"), CommandLine.arguments.count > index + 1 {
            actions.start()
            Validation.renderPreviews(to: CommandLine.arguments[index + 1])
            preferences.detectedWindows = WindowTracker.windows().count
            showSettings()
            Task { @MainActor [self] in
                if let window = settingsWindow {
                    await Validation.renderPanes(window: window, preferences: preferences, to: CommandLine.arguments[index + 1])
                }
                NSApp.terminate(nil)
            }
            return
        }
        preferences.$hideDockIcon.removeDuplicates().sink { [weak self] hidden in
            let reopen = self?.settingsWindow?.isVisible == true
            if NSApp.setActivationPolicy(hidden ? .accessory : .regular), reopen {
                DispatchQueue.main.async { self?.showSettings() }
            }
        }.store(in: &subscriptions)
        installApplicationMenu()
        overlays = OverlayController(preferences: preferences)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem?.isVisible = true
        Publishers.CombineLatest3(preferences.$mode, preferences.$paused, preferences.$temporaryScene)
            .sink { [weak self] mode, paused, scene in self?.refreshMenu(mode: scene?.mode ?? mode, paused: paused) }
            .store(in: &subscriptions)
        if validationSuiteName == nil {
            shortcuts.onToggle = { [weak self] in self?.togglePause() }
            shortcuts.onCommand = { [weak self] in self?.performShortcut($0) }
            shortcuts.apply(enabled: preferences.globalShortcutEnabled, shortcut: preferences.globalShortcut, to: preferences)
            actions.start()
            WeatherShortcuts.updateAppShortcutParameters()
        }
        ready = true
        if let index = CommandLine.arguments.firstIndex(of: "--smoke-test"), CommandLine.arguments.count > index + 1 {
            Validation.smokeTest(delegate: self, output: CommandLine.arguments[index + 1])
        } else if preferences.showSettingsOnLaunch {
            // Background App Intents must not bring the controller in front of the user's work.
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.invokedBySystem, NSApp.isActive || self.preferences.hideDockIcon else { return }
                self.showSettings()
            }
        }
    }

    @MainActor func runSystemCommand(_ command: WeatherCommand) async throws {
        guard validationSuiteName == nil else { throw WeatherCommandError.unavailable }
        invokedBySystem = true
        for _ in 0..<100 where !ready { try await Task.sleep(nanoseconds: 10_000_000) }
        guard ready else { throw WeatherCommandError.unavailable }
        try actions.perform(command)
        await actions.flush()
    }

    @MainActor func applicationDidBecomeActive(_ notification: Notification) {
        if ready, validationSuiteName == nil { actions.synchronize() }
    }

    func refreshMenu(mode: WeatherMode, paused: Bool) {
        statusItem?.button?.image = NSImage(systemSymbolName: paused ? "pause.circle" : mode.symbol, accessibilityDescription: AppIdentity.displayName)
        statusItem?.button?.title = statusItem?.button?.image == nil ? String(AppIdentity.displayName.prefix(1)) : ""
        statusItem?.button?.toolTip = AppIdentity.displayName
        let menu = NSMenu()
        menu.addItem(withTitle: AppIdentity.displayName, action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        for (index, weather) in WeatherMode.allCases.enumerated() {
            let item = menu.addItem(withTitle: weather.title, action: #selector(selectWeather(_:)), keyEquivalent: String(index + 1))
            item.representedObject = weather.rawValue
            item.state = mode == weather ? .on : .off
            item.image = NSImage(systemSymbolName: weather.symbol, accessibilityDescription: nil)
        }
        menu.addItem(withTitle: paused ? String(localized: "Resume") : String(localized: "Pause"), action: #selector(togglePause), keyEquivalent: "p")
        let hide = menu.addItem(withTitle: String(localized: "Hide effects"), action: nil, keyEquivalent: "")
        let lengths = NSMenu()
        for length in PauseLength.allCases {
            let item = lengths.addItem(withTitle: length.title, action: #selector(hideEffects(_:)), keyEquivalent: "")
            item.target = self
            item.tag = length.rawValue
        }
        hide.submenu = lengths
        menu.addItem(withTitle: String(localized: "Clear Accumulation"), action: #selector(clear), keyEquivalent: "k")
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(withTitle: String(localized: "Quit"), action: #selector(quit), keyEquivalent: "q")
        for item in menu.items where item.action != nil { item.target = self }
#if !APP_STORE
        menu.insertItem(updater.menuItem(), at: menu.numberOfItems - 1)
#endif
        menu.delegate = self
        statusItem?.menu = menu
    }

    private func installApplicationMenu() {
        let mainMenu = NSMenu()
        let applicationItem = mainMenu.addItem(withTitle: AppIdentity.displayName, action: nil, keyEquivalent: "")
        let applicationMenu = NSMenu(title: AppIdentity.displayName)
        applicationItem.submenu = applicationMenu
        let settings = applicationMenu.addItem(withTitle: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
#if !APP_STORE
        applicationMenu.addItem(updater.menuItem())
#endif
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: String(localized: "Hide \(AppIdentity.displayName)"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = applicationMenu.addItem(withTitle: String(localized: "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        applicationMenu.addItem(withTitle: String(localized: "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: String(localized: "Quit \(AppIdentity.displayName)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let windowItem = mainMenu.addItem(withTitle: String(localized: "Window"), action: nil, keyEquivalent: "")
        let windowMenu = NSMenu(title: String(localized: "Window"))
        windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let item = menu.addItem(withTitle: String(localized: "Open Settings…"), action: #selector(showSettings), keyEquivalent: "")
        item.target = self
        return menu
    }

    @MainActor @objc func selectWeather(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String, let mode = WeatherMode(rawValue: rawValue) else { return }
        selectMode(mode)
    }
    @MainActor func selectMode(_ mode: WeatherMode) {
        _ = try? actions.perform(.choose(mode.choice))
    }
    @MainActor func performShortcut(_ action: ShortcutAction) {
        switch action {
        case .toggle: togglePause()
        case .clear: clear()
        case .settings: showSettings()
        case .next, .previous:
            let modes = WeatherMode.allCases
            guard let current = modes.firstIndex(of: preferences.scene.mode) else { return }
            let step = action == .next ? 1 : -1
            selectMode(modes[(current + step + modes.count) % modes.count])
        case .favorite1, .favorite2, .favorite3:
            let index = action == .favorite1 ? 0 : (action == .favorite2 ? 1 : 2)
            guard preferences.presets.indices.contains(index) else { NSSound.beep(); return }
            actions.apply(preferences.presets[index])
        }
    }

    @MainActor @objc func selectScene(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let preset = preferences.presets.first(where: { $0.id.uuidString == id }) else { return }
        actions.apply(preset)
    }

    @objc func togglePause() { preferences.paused.toggle() }
    @objc func hideEffects(_ sender: NSMenuItem) {
        if let length = PauseLength(rawValue: sender.tag) { preferences.pause(length) }
    }
    @MainActor @objc func endCountdown(_ sender: NSMenuItem) {
        _ = try? actions.perform(preferences.paused ? .show : .automatic)
    }
    @objc func clear() { overlays?.clear() }
    @objc func quit() { NSApp.terminate(nil) }

    @MainActor @objc func showSettings() {
        if settingsWindow == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            tabs.canPropagateSelectedChildViewControllerTitle = false
            for pane in SettingsPane.allCases {
                let view = SettingsView(pane: pane, preferences: preferences, updater: updater, weather: weather,
                                        login: login, shortcuts: shortcuts,
                                        rendersSnapshot: CommandLine.arguments.contains("--render-previews"),
                                        selectScene: { [weak self] in self?.actions.apply($0) },
                                        selectMode: { [weak self] in self?.selectMode($0) }) { [weak self] in
                    self?.overlays?.clear()
                }
                let item = NSTabViewItem(viewController: NSHostingController(rootView: view))
                item.label = pane.title
                item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
                tabs.addTabViewItem(item)
            }
            let window = NSWindow(contentViewController: tabs)
            window.delegate = self
            window.title = AppIdentity.displayName
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.toolbarStyle = .preference
            window.contentMinSize = NSSize(width: 420, height: 320)
            window.contentMaxSize = NSSize(width: 780, height: 1100)
            let height = min(740, (NSScreen.main?.visibleFrame.height ?? 900) - 118)
            window.setContentSize(NSSize(width: SettingsView.panelWidth, height: max(320, height)))
            window.collectionBehavior = [.moveToActiveSpace]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        if settingsWindow?.isMiniaturized == true {
            settingsWindow?.deminiaturize(nil)
        } else {
            settingsWindow?.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    @MainActor func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard ready, validationSuiteName == nil else { return .terminateNow }
        Task { @MainActor in
            await actions.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        overlays?.stop()
        if let validationSuiteName {
            UserDefaults(suiteName: validationSuiteName)?.removePersistentDomain(forName: validationSuiteName)
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    @MainActor func menuNeedsUpdate(_ menu: NSMenu) {
        let countdownTag = 27301, summaryTag = 27302, favoritesTag = 27303
        for tag in [countdownTag, summaryTag, favoritesTag] {
            if let old = menu.item(withTag: tag) { menu.removeItem(old) }
        }
        if !preferences.presets.isEmpty {
            let favorites = menu.insertItem(withTitle: String(localized: "Favorite scenes"), action: nil, keyEquivalent: "", at: 2)
            favorites.tag = favoritesTag
            let list = NSMenu()
            for preset in preferences.presets {
                let item = list.addItem(withTitle: preset.name, action: #selector(selectScene(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = preset.id.uuidString
                item.image = NSImage(systemSymbolName: preset.scene.mode.symbol, accessibilityDescription: nil)
                item.state = preferences.scene == preset.scene ? .on : .off
            }
            favorites.submenu = list
        }
        if let summary = weather.summary {
            menu.insertItem(withTitle: summary, action: nil, keyEquivalent: "", at: 1).tag = summaryTag
        }
        guard let deadline = actions.countdown else { return }
        let minutes = max(1, Int(ceil(deadline.end.timeIntervalSinceNow / 60)))
        let title: String
        switch deadline.kind {
        case .hidden: title = String(localized: "Hidden · \(minutes) min left · Show Now")
        case .manual(let mode): title = String(localized: "\(mode.title) · \(minutes) min left · Resume Live Weather")
        }
        let item = menu.insertItem(withTitle: title, action: #selector(endCountdown(_:)), keyEquivalent: "", at: 1)
        item.tag = countdownTag
        item.target = self
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
