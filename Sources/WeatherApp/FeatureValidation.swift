import AppKit
import Carbon
import WeatherCore

enum FeatureValidation {
    @MainActor static func run(to path: String) {
        let name = "org.windowweather.features.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        var checks: [String: Bool] = [:]
        defaults.set(0.0, forKey: "wind")
        let calm = Preferences(defaults: defaults)
        checks["legacyCalmWindSelectsCenter"] = calm.wind == 0 && calm.effectiveWind == 0
        defaults.set(-0.38, forKey: "wind")
        let settings = Preferences(defaults: defaults)
        checks["legacyWindPreservesDirectionAndMagnitude"] = settings.wind == -1 && abs(settings.effectiveWind + 0.38) < 0.000001
        checks["newNetworkAndHotkeyFeaturesAreOptIn"] = !settings.liveWeatherEnabled && !settings.globalShortcutEnabled
        settings.windStrength = 0.8
        settings.wind = 1
        let reloaded = Preferences(defaults: defaults)
        checks["independentWindSettingsSurviveReload"] = reloaded.wind == 1 && reloaded.windStrength == 0.8
        checks["legacyAppReadsEffectiveWind"] = defaults.double(forKey: "wind") == 0.8
        settings.wind = 0
        checks["centerStopsWindWithoutDiscardingStrength"] = settings.effectiveWind == 0
            && settings.windStrength == 0.8 && defaults.double(forKey: "wind") == 0
        let centered = Preferences(defaults: defaults)
        checks["centerSelectionSurvivesReload"] = centered.wind == 0
            && centered.windStrength == 0.8 && centered.effectiveWind == 0
        settings.wind = -1
        checks["directionRestoresSavedStrength"] = settings.effectiveWind == -0.8
        settings.excludedApplications = ["org.example.editor": "Editor", "org.example.video": "Video"]
        checks["excludedAppsPersistByBundleID"] = Preferences(defaults: defaults).excludedApplications == settings.excludedApplications
        settings.excludedApplications.removeValue(forKey: "org.example.editor")
        checks["removingOneExclusionPreservesOthers"] = Preferences(defaults: defaults).excludedApplications == ["org.example.video": "Video"]
        settings.movementReactionEnabled = false
        settings.showSettingsOnLaunch = false
        settings.globalShortcut = .space
        checks["desktopOptionsSurviveReload"] = !Preferences(defaults: defaults).movementReactionEnabled
            && !Preferences(defaults: defaults).showSettingsOnLaunch && Preferences(defaults: defaults).globalShortcut == .space
        let city = WeatherCity(id: 1835848, name: "Seoul", latitude: 37.5665, longitude: 126.978)
        settings.weatherCity = city
        settings.fairWeatherMode = .stardust
        checks["cityAndFallbackPersist"] = Preferences(defaults: defaults).weatherCity == city
            && Preferences(defaults: defaults).fairWeatherMode == .stardust
        settings.weatherCity = nil
        checks["cityCanBeRemoved"] = Preferences(defaults: defaults).weatherCity == nil
        do {
            let firstLaunch = Preferences(defaults: defaults)
            firstLaunch.pause(for: 0.12)
            checks["timedPauseHidesEffects"] = firstLaunch.paused && firstLaunch.pauseUntil != nil
        }
        let relaunched = Preferences(defaults: defaults)
        RunLoop.main.run(until: Date().addingTimeInterval(0.20))
        checks["timedPauseResumes"] = !relaunched.paused && relaunched.pauseUntil == nil
            && defaults.object(forKey: "pauseUntil") == nil
        settings.pause(for: 30)
        let originalEnd = settings.pauseUntil
        let resumedSettings = Preferences(defaults: defaults)
        checks["timedPauseRestoresOriginalEnd"] = resumedSettings.paused && resumedSettings.pauseUntil == originalEnd
        resumedSettings.paused = false
        checks["resumedPauseStaysCancelledAfterRelaunch"] = !Preferences(defaults: defaults).paused
        settings.paused = false
        checks["manualResumeCancelsTimer"] = settings.pauseUntil == nil
        let now = Date()
        checks["pauseDurationsInMinutes"] = PauseLength.allCases.prefix(4).compactMap {
            $0.deadline(from: now)?.timeIntervalSince(now)
        } == [900, 1800, 3600, 7200]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let spring = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8))!
        checks["midnightUsesLocalDayAcrossDST"] = PauseLength.today.deadline(from: spring, calendar: calendar)
            == spring.addingTimeInterval(23 * 3600)
        settings.pause(.hour)
        settings.pause(.indefinite)
        let indefinite = Preferences(defaults: defaults)
        checks["indefiniteReplacesTimerAndPersists"] = indefinite.paused && indefinite.pauseUntil == nil
        settings.pause(.fifteen)
        checks["newTimerReplacesIndefinite"] = Preferences(defaults: defaults).pauseUntil == settings.pauseUntil
        settings.paused = false
        settings.setDisplayScale(0.4, for: "external")
        settings.hiddenSnowmanIDs.insert("external")
        settings.effectContrast = .bright
        settings.batteryBehavior = .economical
        let displays = Preferences(defaults: defaults)
        checks["displayAndContrastSettingsPersist"] = displays.displayScales["external"] == 0.4
            && !displays.allowsSnowman(on: "external") && displays.allowsSnowman(on: "main")
            && displays.effectContrast == .bright
        displays.onBattery = true
        checks["batteryMultipliesDisplayIntensity"] = displays.displayIntensity(for: "external") == displays.intensity * 0.2
            && displays.displayIntensity(for: "main") == displays.intensity * 0.5
        displays.setDisplayScale(.nan, for: "external")
        displays.onBattery = false
        checks["powerReturnsToManualIntensity"] = displays.displayIntensity(for: "external") == displays.intensity * 0.4
        checks["batteryRespectsSystemRestrictions"] = BatteryBehavior.allCases.map {
            $0.frameRate(reduceMotion: false, lowPower: false)
        } == [30, 20, 5, 0] && BatteryBehavior.unchanged.frameRate(reduceMotion: false, lowPower: true) == 20
            && BatteryBehavior.economical.frameRate(reduceMotion: true, lowPower: false) == 5
        var suspension = OverlaySuspension()
        let sessionEvents = [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification,
                             NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification]
        let playback = sessionEvents.map { event in
            _ = suspension.update(event)
            return suspension.shouldRun(requested: true)
        }
        checks["screenWakeWaitsForActiveSession"] = playback == [false, false, false, true]
        let overlapping = [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                           NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                           NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification]
        checks["onlyFirstSleepAndFinalWakeChangePlayback"] = overlapping.map { suspension.update($0) }
            == [true, false, false, false, false, true]
        checks["wakeRespectsManualPause"] = !suspension.shouldRun(requested: false) && suspension.shouldRun(requested: true)
        defaults.set(Date(timeIntervalSinceNow: -30), forKey: "pauseUntil")
        let expired = Preferences(defaults: defaults)
        checks["expiredPauseIsClearedOnLaunch"] = !expired.paused && expired.pauseUntil == nil
            && defaults.object(forKey: "pauseUntil") == nil
        defaults.set(Double.nan, forKey: "windStrength")
        checks["invalidSavedWindIsFinite"] = Preferences(defaults: defaults).effectiveWind.isFinite
        defaults.set(Double.nan, forKey: "windDirection")
        checks["invalidSavedDirectionFallsBackToLegacyWind"] = Preferences(defaults: defaults).wind == -1
        defaults.set(8.0, forKey: "windDirection")
        defaults.set(2.0, forKey: "windStrength")
        let clamped = Preferences(defaults: defaults)
        checks["savedWindDirectionAndStrengthAreBounded"] = clamped.wind == 1 && clamped.windStrength == 1
        var clock = Date()
        let service = LiveWeatherService(networkEnabled: false, now: { clock }) { _ in }
        service.configure(enabled: true, city: city, fallback: .snow)
        service.search("Seoul")
        service.refresh(force: true)
        checks["validationCannotStartWeatherNetwork"] = !service.isFetching && !service.isSearching && service.lastUpdated == nil
        // Exercise the command router in isolation without creating Live Activities.
        let commands = WeatherActions(preferences: settings, weather: service, systemActivities: false)
        checks["liveActivitiesAreOptIn"] = !settings.showsLiveActivity
        settings.showsLiveActivity = true
        checks["activityPreferenceSurvivesReload"] = Preferences(defaults: defaults).showsLiveActivity
        checks["eightCommandChoicesMatchModes"] = WeatherChoice.allCases.map(\.rawValue) == WeatherMode.allCases.map(\.rawValue)
        service.configure(enabled: false, city: nil, fallback: .snow)
        do {
            try commands.perform(.automatic)
            checks["commandNeedsWeatherConsent"] = false
        } catch WeatherCommandError.automaticUnavailable {
            checks["commandNeedsWeatherConsent"] = !settings.liveWeatherEnabled
        } catch { checks["commandNeedsWeatherConsent"] = false }
        do {
            for choice in WeatherChoice.allCases {
                let status = try commands.perform(.choose(choice))
                checks["commandChooses" + choice.rawValue] = status.mode == choice && status.manualUntil == nil
            }
            settings.liveWeatherEnabled = true
            settings.weatherCity = city
            service.configure(enabled: true, city: city, fallback: .snow)
            let hidden = try commands.perform(.hide)
            let first = try commands.perform(.choose(.rain))
            clock.addTimeInterval(60)
            let rain = try commands.perform(.choose(.rain))
            checks["reselectingSameEffectExtendsManualOverride"] = first.manualUntil != nil
                && rain.manualUntil == first.manualUntil?.addingTimeInterval(60)
            checks["hiddenCommandRetainsDeadline"] = rain.paused && rain.pauseUntil == hidden.pauseUntil
                && rain.manualUntil != nil && commands.countdown?.kind == .hidden
            let resumed = try commands.perform(.show)
            let again = try commands.perform(.show)
            checks["repeatedShowPreservesManual"] = !resumed.paused && resumed == again
                && resumed.manualUntil == rain.manualUntil && commands.countdown?.kind == .manual(.rain)
            let automatic = try commands.perform(.automatic)
            checks["automaticCommandClearsOnlyManual"] = automatic.manualUntil == nil && automatic.automatic
            let status = try commands.perform(.status)
            checks["readingStatusDoesNotMutate"] = automatic == status
        } catch { checks["commandExecution"] = false }
        let preview = PreviewWeatherView(frame: CGRect(x: 0, y: 0, width: 402, height: 152))
        checks["previewResizesFloorAndFocusMask"] = [402.0, 456, 484, 380, 640].allSatisfy { width in
            preview.configureScene(size: CGSize(width: width, height: 152), hideFront: true)
            let surfaces = preview.simulation.surfaces
            guard let front = surfaces.first(where: { $0.id == 2 }), let mask = preview.hiddenFocusedWindow else { return false }
            return preview.simulation.width == width && surfaces.first { $0.id == 0 }?.width == width
                && mask.x == front.x && mask.width == front.width && mask.y == front.y
        }
        func staticScene(_ intensity: Double, accumulation: Bool, clear: Int = 0) {
            preview.applyWeather(mode: .snow, intensity: intensity, wind: 0, accumulation: accumulation,
                                 paused: false, reduceMotion: true, clearVersion: clear)
        }
        func hasSnow() -> Bool { preview.simulation.piles.contains { $0.heights.contains { $0 > 0 } } }
        staticScene(0, accumulation: false)
        let empty = preview.simulation.particles.isEmpty
        staticScene(1, accumulation: false)
        checks["staticPreviewRespondsToIntensity"] = empty && !preview.simulation.particles.isEmpty && !hasSnow()
        staticScene(1, accumulation: true)
        checks["staticPreviewRestoresAccumulation"] = hasSnow() && preview.paused
        staticScene(1, accumulation: true, clear: 1)
        staticScene(1, accumulation: true, clear: 1)
        checks["staticPreviewKeepsClear"] = !hasSnow() && preview.paused
        let desktop = WeatherSimulation(width: 480, height: 280, seed: 2026)
        desktop.setSurfaces([Surface(id: 0, x: 0, y: 279, width: 480)])
        func hasPiles() -> Bool { desktop.piles.contains { $0.heights.contains { $0 > 0 } } }
        OverlayController.prepareStill(desktop, requestedAt: nil, clearVersion: 0)
        checks["staticDesktopStartsWithSnow"] = !desktop.particles.isEmpty && hasPiles()
        let frozen = desktop.particles
        desktop.clearAccumulation()
        OverlayController.prepareStill(desktop, requestedAt: nil, clearVersion: 0)
        checks["staticDesktopKeepsClearOnResume"] = frozen == desktop.particles && !hasPiles()
        OverlayController.prepareStill(desktop, requestedAt: 0, clearVersion: 1)
        checks["staticDesktopAppliesClearWhilePending"] = !desktop.particles.isEmpty && !hasPiles()
        desktop.intensity = 0
        OverlayController.prepareStill(desktop, requestedAt: 0, clearVersion: 0)
        checks["staticDesktopAllowsZeroIntensity"] = desktop.particles.isEmpty && !hasPiles()
        desktop.intensity = 0.75
        desktop.accumulationEnabled = false
        checks["staticDesktopShowsEveryEffectWithoutPiles"] = WeatherMode.allCases.allSatisfy {
            desktop.mode = $0
            OverlayController.prepareStill(desktop, requestedAt: 0, clearVersion: 0)
            return !desktop.particles.isEmpty && desktop.settledParticles.isEmpty && !hasPiles()
        }
        let hotkey = GlobalShortcutService()
        var received = false
        hotkey.onToggle = { received = true }
        hotkey.apply(enabled: true, shortcut: .s, to: settings)
        checks["nativeHotkeyRegistered"] = hotkey.registered && settings.globalShortcutEnabled
        let collision = GlobalShortcutService()
        let otherSettings = Preferences(defaults: defaults)
        collision.apply(enabled: true, shortcut: .s, to: otherSettings)
        checks["nativeHotkeyConflictReported"] = !collision.registered && collision.error != nil
            && !otherSettings.globalShortcutEnabled && !Preferences(defaults: defaults).globalShortcutEnabled
        collision.apply(enabled: true, shortcut: .p, to: otherSettings)
        hotkey.apply(enabled: true, shortcut: .p, to: settings)
        let afterConflict = Preferences(defaults: defaults)
        checks["nativeHotkeyConflictKeepsPreviousKey"] = collision.registered && hotkey.registered && hotkey.error != nil
            && settings.globalShortcut == .s && afterConflict.globalShortcut == .s && afterConflict.globalShortcutEnabled
        collision.apply(enabled: false, shortcut: .p, to: otherSettings)
        collision.apply(enabled: true, shortcut: .s, to: otherSettings)
        checks["nativeHotkeyPreviousKeyStillReserved"] = !collision.registered && collision.error != nil
        var event: EventRef?
        if CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(), 0, &event) == noErr,
           let event {
            var identifier = EventHotKeyID(signature: 0x57575448, id: GlobalShortcut.s.keyCode)
            SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              MemoryLayout<EventHotKeyID>.size, &identifier)
            SendEventToEventTarget(event, GetApplicationEventTarget())
            ReleaseEvent(event)
        }
        checks["nativeHotkeyCallbackDelivered"] = received
        hotkey.apply(enabled: true, shortcut: .p, to: settings)
        checks["nativeHotkeyCanChangeAfterConflict"] = hotkey.registered && hotkey.error == nil && settings.globalShortcut == .p
        collision.apply(enabled: true, shortcut: .s, to: otherSettings)
        checks["nativeHotkeyReleasedForReuse"] = collision.registered
        collision.apply(enabled: false, shortcut: .s, to: otherSettings)
        hotkey.apply(enabled: false, shortcut: .p, to: settings)
        GlobalShortcutService.validateBindings(checks: &checks)
        checks["dockVisibleByDefault"] = !settings.hideDockIcon
        settings.hideDockIcon = true
        checks["dockChoicePersists"] = Preferences(defaults: defaults).hideDockIcon
        let report: [String: Any] = ["passed": checks.values.allSatisfy { $0 }, "checks": checks,
                                    "note": "Isolated preferences, timers, temporary native hotkey registration and app-local event delivery. Does not change login items or send physical keyboard input; no live weather requests."]
        do {
            let url = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: url)
        } catch { fputs("Feature validation failed: \(error)\n", stderr) }
    }
}
