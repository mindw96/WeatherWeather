import AppKit
import Combine
import WeatherCore

/// Use the animation clock, with a short probe at mouse-down and a longer tail on actual movement.
struct WindowSampling {
    private var activeUntil = 0.0
    private var wasPressed = false
    private var last = -1.0

    mutating func changed(at now: TimeInterval) { activeUntil = now + 0.25 }

    mutating func due(at now: TimeInterval, pressed: Bool, lowPower: Bool) -> Bool {
        if pressed && !wasPressed { activeUntil = max(activeUntil, now + 0.12) }
        wasPressed = pressed
        let interval = now < activeUntil ? (lowPower ? 0.095 : 0) : 0.195
        guard now - last >= interval else { return false }
        last = now
        return true
    }
}

struct OverlaySuspension {
    private static let resumeEvents: [Notification.Name: Notification.Name] = [
        NSWorkspace.willSleepNotification: NSWorkspace.didWakeNotification,
        NSWorkspace.screensDidSleepNotification: NSWorkspace.screensDidWakeNotification,
        NSWorkspace.sessionDidResignActiveNotification: NSWorkspace.sessionDidBecomeActiveNotification
    ]
    static let notifications = Array(resumeEvents.keys) + resumeEvents.values
    private var pending = Set<Notification.Name>()

    func shouldRun(requested: Bool) -> Bool { requested && pending.isEmpty }

    // Only the first suspension and the last matching resume change playback.
    mutating func update(_ event: Notification.Name) -> Bool {
        let wasEmpty = pending.isEmpty
        if let resume = Self.resumeEvents[event] {
            pending.insert(resume)
        } else {
            pending.remove(event)
        }
        return wasEmpty != pending.isEmpty
    }
}

final class OverlayController {
    struct Display {
        let id: String
        var screen: NSScreen
        let frame: CGRect
        let panel: WeatherPanel
        let view: WeatherView
        let snowman: SnowmanOverlay
    }
    private(set) var displays: [Display] = []
    let preferences: Preferences
    private var animationTimer: Timer?
    private var sampling = WindowSampling()
    private var lastWindows: [WindowGeometry] = []
    private var lastSurfaceRefresh = 0.0
    private var powerMonitor: PowerSourceMonitor?
    private var reduceMotion = false
    private var clearVersionAtRequest: Int?
    private var subscriptions: Set<AnyCancellable> = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var lastFrame = ProcessInfo.processInfo.systemUptime
    private var suspension = OverlaySuspension()

    init(preferences: Preferences) {
        self.preferences = preferences
        powerMonitor = PowerSourceMonitor { [weak preferences] value in
            if preferences?.onBattery != value { preferences?.onBattery = value }
        }
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || preferences.activeBatteryBehavior == .still
        if reduceMotion { clearVersionAtRequest = preferences.clearVersion }
        rebuildDisplays()
        // Transition immediately, so a clear or pause in the same turn targets the new mode.
        preferences.$mode.dropFirst().sink { [weak self] mode in
            self?.applyEffects(mode: mode)
        }.store(in: &subscriptions)
        Publishers.CombineLatest3(preferences.$intensity, preferences.$accumulation, preferences.$displayScales)
            .combineLatest(preferences.$wind, preferences.$windStrength, preferences.$movementReactionEnabled)
            .combineLatest(preferences.$adjustments, preferences.$temporaryScene)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.applyEffects() }.store(in: &subscriptions)
        preferences.$effectContrast.sink { [weak self] contrast in
            self?.displays.forEach { $0.view.effectContrast = contrast }
        }.store(in: &subscriptions)
        preferences.$batteryBehavior.combineLatest(preferences.$onBattery).dropFirst()
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.refreshPower() }.store(in: &subscriptions)
        preferences.$snowmanAppearance.combineLatest(preferences.$temporaryScene).dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSnowmen() }.store(in: &subscriptions)
        preferences.$editingSnowmanDisplayID.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSnowmen() }.store(in: &subscriptions)
        preferences.$snowmanPositions.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.displays.forEach { $0.snowman.applySavedPosition() }
            }.store(in: &subscriptions)
        preferences.$excludedApplications.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSurfaces() }.store(in: &subscriptions)
        preferences.$paused.sink { [weak self] paused in self?.setRunning(!paused) }.store(in: &subscriptions)
        preferences.$disabledDisplayIDs.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                for display in self.displays where !self.preferences.isDisplayEnabled(display.id) {
                    display.view.simulation.reset()
                    display.view.simulation.setSurfaces([])
                    display.view.windowGeometry = []
                    display.view.hiddenFocusedWindow = nil
                    display.view.hiddenWindows = []
                }
                self.refreshSurfaces()
                self.setRunning(!self.preferences.paused)
            }.store(in: &subscriptions)
        // @Published emits before storage changes; read the updated policy on
        // the next main-run-loop turn so disabling it clears existing piles.
        preferences.$accumulateOnFullScreen.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSurfaces() }.store(in: &subscriptions)
        preferences.$showEffectsOnFocusedWindow.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSurfaces() }.store(in: &subscriptions)
        Publishers.CombineLatest3(preferences.$mode, preferences.$showSnowman, preferences.$hiddenSnowmanIDs)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshSnowmen() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.rebuildDisplays() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .sink { [weak self] _ in self?.setRunning(!(self?.preferences.paused ?? true)) }.store(in: &subscriptions)
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                     object: nil, queue: .main) { [weak self] _ in
            self?.refreshPower()
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                     object: nil, queue: .main) { [weak self] _ in
            self?.refreshSurfaces()
        })
        for name in OverlaySuspension.notifications {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                if name == NSWorkspace.didWakeNotification { self?.powerMonitor?.refresh() }
                guard let self, self.suspension.update(name) else { return }
                self.setRunning(!self.preferences.paused)
            })
        }
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            if self?.preferences.editingSnowmanDisplayID != nil { self?.preferences.editingSnowmanDisplayID = nil }
            self?.refreshSurfaces(spaceChanged: true)
        })
    }

    private func refreshPower() {
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || preferences.activeBatteryBehavior == .still
        if reduce != reduceMotion {
            reduceMotion = reduce
            clearVersionAtRequest = nil
        }
        applyEffects()
        setRunning(!preferences.paused)
    }

    private func applyEffects(mode: WeatherMode? = nil) {
        let scene = preferences.scene
        let target = mode ?? scene.mode
        for display in displays {
            let view = display.view
            let simulation = view.simulation
            let intensity = preferences.displayIntensity(for: display.id)
            if reduceMotion, simulation.mode != target || simulation.intensity != intensity
                || simulation.accumulationEnabled != scene.accumulation || simulation.wind != scene.effectiveWind {
                clearVersionAtRequest = preferences.clearVersion
            }
            let animate = display.panel.isVisible && !reduceMotion
            view.transition(to: target, animated: animate)
            simulation.intensity = intensity
            simulation.setWind(scene.effectiveWind, animated: animate)
            simulation.movementReactionEnabled = scene.movementReactionEnabled && !reduceMotion
            if !scene.accumulation && simulation.accumulationEnabled { view.finishTransition() }
            simulation.accumulationEnabled = scene.accumulation
            if clearVersionAtRequest == nil { view.needsDisplay = true }
        }
    }

    func rebuildDisplays() {
        if preferences.editingSnowmanDisplayID != nil { preferences.editingSnowmanDisplayID = nil }
        var previous = displays
        displays = NSScreen.screens.enumerated().map { index, screen in
            let id = DisplayIdentity.key(for: screen)
            if let match = previous.firstIndex(where: { $0.id == id && $0.frame == screen.frame }) {
                var display = previous.remove(at: match)
                display.screen = screen
                return display
            }
            let panel = WeatherPanel(screen: screen)
            let view = WeatherView(frame: NSRect(origin: .zero, size: screen.frame.size), seed: UInt64(index + 2026))
            view.simulation.mode = preferences.scene.mode
            view.simulation.intensity = preferences.displayIntensity(for: id)
            view.effectContrast = preferences.effectContrast
            view.simulation.wind = preferences.scene.effectiveWind
            view.simulation.movementReactionEnabled = preferences.scene.movementReactionEnabled && !reduceMotion
            view.simulation.accumulationEnabled = preferences.scene.accumulation
            view.showSnowman = false // Dedicated panel handles desktop dragging.
            panel.contentView = view
            panel.setFrame(screen.frame, display: false)
            return Display(id: id, screen: screen, frame: screen.frame, panel: panel, view: view,
                           snowman: SnowmanOverlay(screen: screen, preferences: preferences))
        }
        previous.forEach { $0.snowman.close(); $0.panel.close() }
        setRunning(!preferences.paused)
        if animationTimer == nil { refreshSurfaces() }
    }

    func refreshSurfaces(running: Bool? = nil, spaceChanged: Bool = false, sampleTime: TimeInterval? = nil) {
        let active = displays.filter { preferences.isDisplayEnabled($0.id) }
        guard !active.isEmpty else {
            if preferences.detectedWindows != 0 { preferences.detectedWindows = 0 }
            refreshSnowmen(running: running)
            return
        }
        let excluded = Set(displays.flatMap { [UInt32($0.panel.windowNumber), UInt32($0.snowman.panel.windowNumber)] })
        let windows = WindowTracker.windows(excluding: excluded)
        // Skip redundant burst work, keeping normal focus and cross-display synchronization.
        if let sampleTime {
            if windows != lastWindows { sampling.changed(at: sampleTime) }
            else if reduceMotion || sampleTime - lastSurfaceRefresh < 0.195 { return }
            lastSurfaceRefresh = sampleTime
        }
        lastWindows = windows
        let focusedID = preferences.showEffectsOnFocusedWindow ? nil : WindowTracker.focusedWindowID(in: windows)
        let excludedPIDs: Set<Int32> = preferences.excludedApplications.isEmpty ? [] : Set(NSWorkspace.shared.runningApplications.compactMap { app -> Int32? in
            guard let id = app.bundleIdentifier, preferences.excludedApplications[id] != nil else { return nil }
            return app.processIdentifier
        })
        var detectedWindowIDs = Set<UInt32>()
        // Harvest before removing off-display windows so a drag to another monitor
        // carries its local accumulation across. Floor state remains per display.
        let accumulated = active.count > 1 ? active.map { $0.view.simulation.accumulationSnapshot } : []
        for display in active {
            let policy = WindowTracker.fullScreenPolicy(screen: display.screen)
            let local = WindowTracker.localWindows(windows, screen: display.screen).map { window in
                var window = window
                if policy.isScreenFilling(window) { window.cornerRadius = 0 }
                return window
            }
            detectedWindowIDs.formUnion(local.map(\.id))
            if spaceChanged { Self.resetFloorIfWindowsChanged(in: display.view, to: local) }
            display.view.windowGeometry = local
            display.view.hiddenWindows = local.filter { $0.ownerProcessID.map(excludedPIDs.contains) ?? false }
            // Visibility only: leave collisions and existing piles intact so a
            // focus switch or re-enabling the option restores the scene naturally.
            display.view.hiddenFocusedWindow = FocusedWindowPolicy.hiddenWindow(
                in: local, focusedWindowID: focusedID,
                showEffectsOnFocusedWindow: preferences.showEffectsOnFocusedWindow
            )
            let surfaces = policy.surfaces(for: local, accumulateOnFullScreen: preferences.accumulateOnFullScreen)
            display.view.simulation.setSurfaces(surfaces, inheriting: accumulated)
            display.view.needsDisplay = true
        }
        if preferences.detectedWindows != detectedWindowIDs.count { preferences.detectedWindows = detectedWindowIDs.count }
        refreshSnowmen(running: running)
    }

    // AppKit announces a Space switch globally. Only reset a display's floor when
    // its visible window identities changed. setSurfaces handles departed windows.
    static func resetFloorIfWindowsChanged(in view: WeatherView, to windows: [WindowGeometry]) {
        guard Set(view.windowGeometry.map(\.id)) != Set(windows.map(\.id)) else { return }
        let simulation = view.simulation
        simulation.setSurfaces(simulation.surfaces.filter { $0.id != 0 })
    }

    private func refreshSnowmen(running: Bool? = nil) {
        let show = preferences.activeBatteryBehavior != .pause && suspension.shouldRun(requested: running ?? !preferences.paused)
        for display in displays {
            display.snowman.update(running: show && preferences.allowsSnowman(on: display.id),
                                   mode: preferences.scene.mode, enabled: preferences.scene.showSnowman,
                                   hiddenWindow: display.view.hiddenFocusedWindow,
                                   appearance: preferences.scene.snowmanAppearance, hiddenWindows: display.view.hiddenWindows,
                                   windowGeometry: display.view.windowGeometry)
        }
    }

    private func setRunning(_ requested: Bool) {
        animationTimer?.invalidate()
        animationTimer = nil
        sampling = WindowSampling()
        let battery = preferences.activeBatteryBehavior
        let running = suspension.shouldRun(requested: requested && battery != .pause)
        displays.forEach {
            if running && preferences.isDisplayEnabled($0.id) {
                $0.panel.orderFrontRegardless()
            } else {
                $0.view.finishTransition()
                $0.view.simulation.wind = preferences.scene.effectiveWind
                $0.panel.orderOut(nil)
            }
        }
        refreshSnowmen(running: running)
        guard running, displays.contains(where: { preferences.isDisplayEnabled($0.id) }) else { return }
        lastFrame = ProcessInfo.processInfo.systemUptime
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled || battery == .economical
        let fps = battery.frameRate(reduceMotion: reduceMotion, lowPower: lowPower)
        let animation = Timer(timeInterval: 1 / fps, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let delta = min(0.1, max(0, now - self.lastFrame))
            self.lastFrame = now
            if self.reduceMotion || self.sampling.due(at: now, pressed: NSEvent.pressedMouseButtons & 1 != 0, lowPower: lowPower) {
                self.refreshSurfaces(sampleTime: now)
            }
            if self.clearVersionAtRequest != nil { self.refreshStaticWeather() }
            for display in self.displays where self.preferences.isDisplayEnabled(display.id) {
                if !self.reduceMotion {
                    display.view.simulation.update(deltaTime: delta)
                    display.view.needsDisplay = true
                }
                display.snowman.updateHitTesting()
            }
        }
        animation.tolerance = 0.003
        RunLoop.main.add(animation, forMode: .common)
        animationTimer = animation
        refreshSurfaces(running: running)
        if reduceMotion { refreshStaticWeather() }
    }

    // Coalesce slider changes on the tracking clock, preserving a frozen scene across sleep and pause.
    private func refreshStaticWeather() {
        for display in displays where preferences.isDisplayEnabled(display.id) {
            Self.prepareStill(display.view.simulation, requestedAt: clearVersionAtRequest,
                              clearVersion: preferences.clearVersion)
            display.view.needsDisplay = true
        }
        clearVersionAtRequest = nil
    }

    static func prepareStill(_ simulation: WeatherSimulation, requestedAt: Int?, clearVersion: Int) {
        if requestedAt != nil { simulation.reset() }
        guard simulation.particles.isEmpty, simulation.intensity > 0 else { return }
        for _ in 0..<240 { simulation.update(deltaTime: 0.1) }
        // A clear during a pending settings change must also apply to the newly prepared scene.
        if let requestedAt, requestedAt != clearVersion { simulation.clearAccumulation() }
    }

    func clear() {
        preferences.clearVersion += 1
        displays.forEach {
            $0.view.finishTransition()
            $0.view.simulation.clearAccumulation()
            $0.view.needsDisplay = true
        }
    }

    func stop() {
        powerMonitor = nil
        subscriptions.removeAll()
        animationTimer?.invalidate()
        displays.forEach { $0.snowman.close(); $0.panel.close() }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
    }
}
