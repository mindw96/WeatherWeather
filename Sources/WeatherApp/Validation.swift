import AppKit
import WeatherCore

/// Local validation hooks. Only our synthetic windows/artwork are written to disk.
enum Validation {
    private static var smokeDiagnostics: [String: Any] = [:]

    /// Can be called before overlay creation. Locked sessions do not provide a
    /// reliable interactive window-compositor test, even when APIs return bounds.
    @discardableResult
    static func blockGUIValidationIfNeeded(output: String) -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let locked = session?["CGSSessionScreenIsLocked"] as? Bool
        let onConsole = session?[kCGSessionOnConsoleKey as String] as? Bool
        let active = session?["CGSSessionUserIsActive"] as? Bool
        var diagnostics: [String: Any] = ["dictionaryAvailable": session != nil]
        if let locked { diagnostics["screenLocked"] = locked }
        if let onConsole { diagnostics["onConsole"] = onConsole }
        if let active { diagnostics["userIsActive"] = active }
        smokeDiagnostics["guiSession"] = diagnostics
        let reason: String?
        if locked == true {
            reason = "The GUI session is locked. Unlock it before running interactive validation."
        } else if onConsole == false {
            reason = "The GUI session is not on the active console. Interactive validation was not run."
        } else {
            reason = nil
        }
        // NSApp.isActive is intentionally not a precondition: accessory apps
        // normally start inactive and activate only when presenting their fixture.
        guard let reason else { return false }
        writeSmoke(checks: ["interactiveSessionAvailable": false], output: output, blockedReason: reason)
        NSApp.terminate(nil)
        return true
    }

    @MainActor static func renderPanes(window: NSWindow, preferences: Preferences, to directory: String) async {
        guard let tabs = window.contentViewController as? NSTabViewController else { return }
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            window.appearance = NSAppearance(named: appearance)
            let suffix = appearance == .darkAqua ? "" : "-light"
            for pane in SettingsPane.allCases {
                tabs.selectedTabViewItemIndex = pane.rawValue
                try? await Task.sleep(for: .milliseconds(400))
                let name = pane == .effects ? "settings" : "settings-\(pane)"
                renderSettings(window: window, to: directory, filename: "\(name)\(suffix)-preview.png")
                if pane == .weather && appearance == .aqua {
                    preferences.liveWeatherEnabled = true
                    preferences.weatherOptions.useDayNight = true
                    try? await Task.sleep(for: .milliseconds(300))
                    renderSettings(window: window, to: directory, filename: "settings-weather-options-preview.png")
                    preferences.liveWeatherEnabled = false
                }
                if pane == .effects && appearance == .darkAqua {
                    preferences.effectContrast = .high
                    try? await Task.sleep(for: .milliseconds(220))
                    renderSettings(window: window, to: directory, filename: "settings-contrast-preview.png")
                    preferences.effectContrast = .standard
                    preferences.showEffectsOnFocusedWindow = false
                    try? await Task.sleep(for: .milliseconds(120))
                    renderSettings(window: window, to: directory, filename: "settings-focus-hidden-preview.png")
                    preferences.showEffectsOnFocusedWindow = true
                }
            }
        }
        window.setContentSize(NSSize(width: window.contentMinSize.width, height: 510))
        tabs.selectedTabViewItemIndex = SettingsPane.effects.rawValue
        preferences.mode = .cherryBlossom
        try? await Task.sleep(for: .milliseconds(400))
        renderSettings(window: window, to: directory, filename: "settings-compact-preview.png")
    }

    static func renderSettings(window: NSWindow, to directory: String, filename: String = "settings-preview.png") {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return }
        do { try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(filename)) }
        catch { fputs("Settings preview failed: \(error)\n", stderr) }
    }

    static func renderPreviews(to directory: String) {
        do {
            let url = URL(fileURLWithPath: directory, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            for mode in WeatherMode.allCases {
                let view = WeatherView(frame: NSRect(x: 0, y: 0, width: 800, height: 480))
                view.demoBackground = true
                view.simulation.mode = mode
                view.simulation.intensity = 0.8
                view.simulation.wind = 0.2
                view.simulation.setSurfaces([
                    Surface(id: 1, x: 65, y: 270, width: 370, cornerRadius: WindowTracker.estimatedCornerRadius),
                    Surface(id: 2, x: 460, y: 170, width: 280, cornerRadius: WindowTracker.estimatedCornerRadius),
                    Surface(id: 0, x: 0, y: 479, width: 800)
                ])
                for _ in 0..<3600 { view.simulation.update(deltaTime: 1.0 / 30.0) }
                guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 480, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                      let context = NSGraphicsContext(bitmapImageRep: bitmap) else { continue }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                context.cgContext.translateBy(x: 0, y: 480)
                context.cgContext.scaleBy(x: 1, y: -1)
                view.draw(view.bounds)
                NSGraphicsContext.restoreGraphicsState()
                if let data = bitmap.representation(using: .png, properties: [:]) {
                    try data.write(to: url.appendingPathComponent("\(mode.rawValue)-preview.png"))
                }
            }
        } catch { fputs("Preview failed: \(error)\n", stderr) }
        CornerValidation.run(to: directory)
    }

    static func smokeTest(delegate: AppDelegate, output: String) {
        guard !blockGUIValidationIfNeeded(output: output) else { return }
        var checks: [String: Bool] = [:]
        var sampling = WindowSampling()
        checks["trackingCoastsAtFiveHz"] = sampling.due(at: 0, pressed: false, lowPower: false)
            && !sampling.due(at: 0.1, pressed: false, lowPower: false)
            && sampling.due(at: 0.2, pressed: false, lowPower: false)
        checks["trackingProbesDragImmediately"] = sampling.due(at: 0.23, pressed: true, lowPower: false)
        sampling.changed(at: 0.23)
        checks["trackingFollowsMotionAndRespectsLowPower"] = sampling.due(at: 0.26, pressed: true, lowPower: false)
            && !sampling.due(at: 0.31, pressed: true, lowPower: true)
            && sampling.due(at: 0.36, pressed: true, lowPower: true)
            && !sampling.due(at: 0.5, pressed: true, lowPower: false)
        let preview = WeatherView(frame: CGRect(x: 0, y: 0, width: 204, height: 120))
        preview.transition(to: .rain, animated: true, now: 1)
        checks["effectTransitionHasIntermediateFrame"] = abs(preview.transitionProgress(at: 1.09) - 0.5) < 0.001
        preview.transition(to: .autumn, animated: true, now: 1.09)
        checks["effectTransitionCanRetarget"] = preview.simulation.mode == .autumn
            && preview.transitionProgress(at: 1.09) == 0 && preview.transitionProgress(at: 1.28) == 1
        preview.transition(to: .snow, animated: false, now: 1.1)
        checks["reducedMotionSkipsTransition"] = preview.simulation.mode == .snow && preview.transitionProgress(at: 1.1) == 1
        guard let screen = NSScreen.main, let overlays = delegate.overlays else {
            writeSmoke(checks: ["displayAvailable": false], output: output)
            NSApp.terminate(nil)
            return
        }
        let frame = NSRect(x: screen.visibleFrame.minX + 100, y: screen.visibleFrame.minY + 120, width: 380, height: 250)
        let fixture = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        fixture.title = "Window Weather · local validation"
        fixture.isReleasedWhenClosed = false
        fixture.collectionBehavior = [.fullScreenPrimary, .moveToActiveSpace]
        NSApp.activate(ignoringOtherApps: true)
        fixture.makeKeyAndOrderFront(nil)
        let id = UInt32(fixture.windowNumber)
        checks["oneOverlayPerDisplay"] = overlays.displays.count == NSScreen.screens.count
        checks["clickThroughNonactivatingPanels"] = overlays.displays.allSatisfy {
            $0.panel.ignoresMouseEvents && !$0.panel.canBecomeKey && !$0.panel.canBecomeMain && !$0.panel.isOpaque
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            overlays.refreshSurfaces()
            checks.merge(checkExternalWindow(overlays: overlays)) { _, new in new }
            checks["realWindowDetected"] = WindowTracker.windows().contains { $0.id == id }
            checks["windowSurfaceCreated"] = overlays.displays.contains { $0.view.simulation.surfaces.contains { $0.id == id } }
            let curvedSurface = overlays.displays.flatMap { $0.view.simulation.surfaces }.first { $0.id == id }
            checks["trackedWindowUsesEstimatedCurve"] = curvedSurface?.cornerRadius == WindowTracker.estimatedCornerRadius
            checks["screenFloorsRemainFlat"] = overlays.displays.flatMap { $0.view.simulation.piles }
                .filter { $0.surfaceID == 0 }.allSatisfy { $0.cornerRadius == 0 }
            if let bundleID = Bundle.main.bundleIdentifier {
                delegate.preferences.excludedApplications = [bundleID: "Validation fixture"]
                overlays.refreshSurfaces()
                checks["excludedAppWindowsHiddenByBundleID"] = overlays.displays.contains {
                    $0.view.hiddenWindows.contains { $0.id == id }
                }
                checks["excludedAppRemainsOccluderAndSurface"] = overlays.displays.contains {
                    $0.view.windowGeometry.contains { $0.id == id } && $0.view.simulation.surfaces.contains { $0.id == id }
                }
                delegate.preferences.excludedApplications = [:]
                overlays.refreshSurfaces()
                checks["excludedAppRestoresWithoutRestart"] = overlays.displays.allSatisfy { $0.view.hiddenWindows.isEmpty }
            }
            let before = WindowTracker.windows().first { $0.id == id }
            let frameBeforeMove = fixture.frame
            fixture.setFrameOrigin(NSPoint(x: fixture.frame.minX + 45, y: fixture.frame.minY + 35))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                overlays.refreshSurfaces()
                let after = WindowTracker.windows().first { $0.id == id }
                // CG visible bounds can be inset from AppKit's decorated frame.
                let expectedX = (before?.x ?? 0) + fixture.frame.minX - frameBeforeMove.minX
                let expectedY = (before?.y ?? 0) - (fixture.frame.maxY - frameBeforeMove.maxY)
                checks["windowMoveTracked"] = before != nil && after != nil && (before!.x != after!.x || before!.y != after!.y)
                    && abs(after!.x - expectedX) < 2 && abs(after!.y - expectedY) < 2
                smokeDiagnostics["windowMove"] = ["before": before.map { [$0.x, $0.y] } ?? [],
                                                   "after": after.map { [$0.x, $0.y] } ?? [],
                                                   "expected": [expectedX, expectedY]]
                let frameBeforeResize = fixture.frame
                fixture.setContentSize(NSSize(width: 460, height: 270))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    overlays.refreshSurfaces()
                    let expectedWidth = (after?.width ?? 0) + fixture.frame.width - frameBeforeResize.width
                    checks["windowResizeTracked"] = after != nil && (WindowTracker.windows().first { $0.id == id }.map { abs($0.width - expectedWidth) < 2 } ?? false)
                    checks["animationProducedParticles"] = overlays.displays.contains { !$0.view.simulation.particles.isEmpty }
                    checkDisplayTransfer(fixture: fixture, overlays: overlays) { transferred in
                        if let transferred { checks["accumulationFollowsWindowBetweenDisplays"] = transferred }
                        // Fireflies drift about 480 pt in 30 simulated seconds. A centered portrait window can be out of reach.
                        if let screen = fixture.screen {
                            fixture.setFrameTopLeftPoint(NSPoint(x: fixture.frame.minX, y: screen.visibleFrame.maxY - 120))
                        }
                        checkFocusedWindowOption(fixture: fixture, delegate: delegate) { focusChecks in
                        checks.merge(focusChecks) { _, new in new }
                        checks.merge(checkDecorativeModes(delegate: delegate, fixtureID: id)) { _, new in new }
                        checkFullScreenOption(fixture: fixture, delegate: delegate) { fullScreenChecks in
                        checks.merge(fullScreenChecks) { _, new in new }
                        checkNativeFullScreen(fixture: fixture, delegate: delegate) { nativeChecks in
                        checks.merge(nativeChecks) { _, new in new }
                        delegate.preferences.paused = true
                        checks["pauseHidesOverlays"] = overlays.displays.allSatisfy { !$0.panel.isVisible }
                        delegate.preferences.paused = false
                        checks["resumeShowsOverlays"] = overlays.displays.allSatisfy { $0.panel.isVisible }
                        overlays.clear()
                        checks["clearRemovesAccumulation"] = overlays.displays.allSatisfy { $0.view.simulation.piles.allSatisfy { $0.heights.allSatisfy { $0 == 0 } } }
                        fixture.close()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            overlays.refreshSurfaces()
                            checks["closedWindowRemoved"] = overlays.displays.allSatisfy { !$0.view.simulation.surfaces.contains { $0.id == id } }
                            checkControllerAccess(delegate: delegate) { controllerChecks in
                                checks.merge(controllerChecks) { _, new in new }
                                DisplaySelectionValidation.run(overlays: overlays) { displayChecks in
                                    checks.merge(displayChecks) { _, new in new }
                                    writeSmoke(checks: checks, output: output)
                                    NSApp.terminate(nil)
                                }
                            }
                        }
                        }
                        }
                        }
                    }
                }
            }
        }
    }

    private static func checkExternalWindow(overlays: OverlayController) -> [String: Bool] {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--expect-external-window") else { return [:] }
        guard arguments.count > index + 2, let externalID = UInt32(arguments[index + 1]),
              let externalPID = Int32(arguments[index + 2]) else {
            return ["externalProcessWindowArgumentsValid": false]
        }
        let external = WindowTracker.windows().first { $0.id == externalID }
        smokeDiagnostics["externalProcessWindow"] = ["expectedID": externalID,
            "expectedPID": externalPID, "observedPID": external?.ownerProcessID ?? -1,
            "bounds": external.map { [$0.x, $0.y, $0.width, $0.height] } ?? []]
        return ["externalProcessWindowTracked": externalPID != ProcessInfo.processInfo.processIdentifier
                    && external?.ownerProcessID == externalPID,
                "externalProcessWindowSurfaceCreated": overlays.displays.contains { display in
                    display.view.simulation.surfaces.contains { $0.id == externalID }
                }]
    }

    /// Exercises the actual menu actions and window lifecycle. This does not
    /// synthesize physical clicks on the system Dock or menu bar.
    private static func checkControllerAccess(delegate: AppDelegate,
                                              completion: @escaping ([String: Bool]) -> Void) {
        let settingsAction = #selector(AppDelegate.showSettings)
        func preview(in view: NSView?) -> PreviewWeatherView? {
            guard let view else { return nil }
            if let preview = view as? PreviewWeatherView { return preview }
            return view.subviews.lazy.compactMap { preview(in: $0) }.first
        }
        func settingsItem(in menu: NSMenu?) -> NSMenuItem? {
            guard let menu else { return nil }
            for item in menu.items {
                if item.action == settingsAction { return item }
                if let nested = settingsItem(in: item.submenu) { return nested }
            }
            return nil
        }
        func invoke(_ item: NSMenuItem?) -> Bool {
            guard let item, let action = item.action else { return false }
            return NSApp.sendAction(action, to: item.target, from: item)
        }
        let appItem = settingsItem(in: NSApp.mainMenu)
        let statusItem = settingsItem(in: delegate.statusItem?.menu)
        let dockItem = settingsItem(in: delegate.applicationDockMenu(NSApp))
        var checks: [String: Bool] = [
            "dockActivationEnabled": NSApp.activationPolicy() == .regular
                && (Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool) != true,
            "menuBarControllerAvailable": delegate.statusItem?.isVisible == true
                && (delegate.statusItem?.button?.image != nil || !(delegate.statusItem?.button?.title ?? "").isEmpty),
            "applicationSettingsShortcutAvailable": appItem?.keyEquivalent == ","
                && appItem?.keyEquivalentModifierMask == .command
        ]
        delegate.settingsWindow?.close()
        let appActionSent = invoke(appItem)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let controller = delegate.settingsWindow else {
                checks["applicationMenuOpensController"] = false
                completion(checks)
                return
            }
            checks["applicationMenuOpensController"] = appActionSent && controller.isVisible
            let settingsPreview = preview(in: controller.contentView)
            func previewIsReady() -> Bool {
                guard let current = preview(in: controller.contentView) else { return false }
                return (current.animationTimer?.isValid == true) == !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
            let tabs = controller.contentViewController as? NSTabViewController
            checks["fourNativeSettingsPanes"] = tabs?.tabStyle == .toolbar && controller.toolbar != nil
                && tabs?.tabViewItems.map(\.label) == SettingsPane.allCases.map(\.title)
            checks["previewMatchesRenderedBounds"] = settingsPreview.map {
                $0.bounds.width > 0 && $0.simulation.width == $0.bounds.width
                    && $0.simulation.surfaces.first { $0.id == 0 }?.width == $0.bounds.width
            } ?? false
            checks["settingsPreviewAnimatesWhenVisible"] = previewIsReady()
            controller.close()
            let statusActionSent = invoke(statusItem)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                checks["statusMenuReopensController"] = statusActionSent && controller.isVisible
                    && delegate.settingsWindow === controller
                controller.close()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    checks["closedControllerKeepsWeatherRunning"] = !controller.isVisible
                        && (delegate.overlays?.displays.allSatisfy { $0.panel.isVisible } ?? false)
                    checks["closedSettingsPreviewStopsTimer"] = settingsPreview != nil && settingsPreview?.animationTimer == nil
                    let dockActionSent = invoke(dockItem)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        checks["dockMenuReopensController"] = dockActionSent && controller.isVisible
                            && delegate.settingsWindow === controller
                        checks["reopenedSettingsPreviewResumesTimer"] = previewIsReady()
                        controller.miniaturize(nil)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            let wasMiniaturized = controller.isMiniaturized
                            checks["minimizedSettingsPreviewStopsTimer"] = settingsPreview != nil && settingsPreview?.animationTimer == nil
                            let handled = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
                            // Wait for the Dock animation and AppKit's occlusion notification on every display.
                            Task { @MainActor in
                                for _ in 0..<40 {
                                    if controller.isKeyWindow && controller.occlusionState.contains(.visible) && previewIsReady() { break }
                                    try? await Task.sleep(for: .milliseconds(50))
                                }
                                checks["dockReopenRestoresMinimizedController"] = wasMiniaturized && handled
                                    && !controller.isMiniaturized && controller.isVisible
                                    && delegate.settingsWindow === controller
                                checks["restoredSettingsPreviewResumesTimer"] = previewIsReady()
                                checks["controllerIsKeyAfterReopen"] = controller.isKeyWindow
                                checks["controllerVisibleOnConnectedDisplay"] = NSScreen.screens.contains {
                                    $0.visibleFrame.intersects(controller.frame)
                                }
                                smokeDiagnostics["controllerAccess"] = [
                                    "activationPolicy": NSApp.activationPolicy().rawValue,
                                    "statusItemVisible": delegate.statusItem?.isVisible ?? false,
                                    "settingsFrame": [controller.frame.minX, controller.frame.minY,
                                                      controller.frame.width, controller.frame.height],
                                    "wasMiniaturized": wasMiniaturized,
                                    "appActive": NSApp.isActive, "canBecomeKey": controller.canBecomeKey,
                                    "note": "AppKit menu-action dispatch and reopen callbacks; physical Dock/menu-bar clicks are not injected."
                                ]
                                let cover = NSWindow(contentRect: controller.frame.insetBy(dx: -30, dy: -30),
                                                     styleMask: .borderless, backing: .buffered, defer: false)
                                cover.isReleasedWhenClosed = false
                                cover.backgroundColor = .windowBackgroundColor
                                cover.level = .floating
                                cover.orderFrontRegardless()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                    checks["coveredSettingsPreviewStopsTimer"] = !controller.occlusionState.contains(.visible)
                                        && settingsPreview != nil && settingsPreview?.animationTimer == nil
                                    cover.close()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                        checks["uncoveredSettingsPreviewResumesTimer"] = previewIsReady()
                                        tabs?.selectedTabViewItemIndex = SettingsPane.displays.rawValue
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                            checks["switchingPanesStopsPreview"] = settingsPreview != nil && settingsPreview?.animationTimer == nil
                                            tabs?.selectedTabViewItemIndex = SettingsPane.effects.rawValue
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                                checks["returningToEffectsRestoresPreview"] = previewIsReady()
                                                controller.close()
                                                finishControllerChecks(previous: checks, completion: completion)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @MainActor private static func finishControllerChecks(previous: [String: Bool],
                                                          completion: @escaping ([String: Bool]) -> Void) {
        guard let delegate = NSApp.delegate as? AppDelegate else {
            completion(previous.merging(["appDelegateAvailable": false]) { _, result in result })
            return
        }
        Task {
            let additional = await checkQuickControls(delegate)
            completion(previous.merging(additional) { _, result in result })
        }
    }

    @MainActor private static func checkQuickControls(_ delegate: AppDelegate) async -> [String: Bool] {
        let prefs = delegate.preferences
        var checks: [String: Bool] = [:]
        let initial = prefs.scene
        prefs.hideDockIcon = true
        try? await Task.sleep(for: .milliseconds(400))
        let reopened = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        checks["hiddenDockReopenFindsSettings"] = reopened && NSApp.activationPolicy() == .accessory
            && delegate.settingsWindow?.isVisible == true && delegate.statusItem?.isVisible == true
        delegate.settingsWindow?.close()
        delegate.performShortcut(.settings)
        checks["shortcutReopensSettings"] = delegate.settingsWindow?.isVisible == true
        delegate.settingsWindow?.close()
        prefs.hideDockIcon = false
        prefs.mode = .snow
        prefs.saveScene(named: "One")
        delegate.performShortcut(.previous)
        checks["previousWrapsToLastEffect"] = prefs.mode == WeatherMode.allCases.last
        prefs.saveScene(named: "Two")
        delegate.performShortcut(.next)
        checks["nextWrapsToFirstEffect"] = prefs.mode == .snow
        delegate.performShortcut(.favorite2)
        checks["favoriteShortcutAppliesScene"] = prefs.mode == WeatherMode.allCases.last
        if let menu = delegate.statusItem?.menu {
            delegate.menuNeedsUpdate(menu)
            delegate.menuNeedsUpdate(menu)
            let items = menu.items.compactMap { $0.submenu }.flatMap { $0.items }
            let saved = items.filter { $0.action == #selector(AppDelegate.selectScene(_:)) }
            if let first = saved.first { delegate.selectScene(first) }
            checks["menuScenesAreCurrentAndUnique"] = saved.count == 2 && prefs.mode == .snow
            if let item = items.first(where: { $0.action == #selector(AppDelegate.hideEffects(_:)) && $0.tag == 120 }) {
                delegate.hideEffects(item)
                checks["menuCanPauseForTwoHours"] = prefs.paused && abs((prefs.pauseUntil?.timeIntervalSinceNow ?? 0) - 7200) < 5
                prefs.paused = false
            }
        }
        prefs.presets.removeAll()
        prefs.scene = initial
        try? await Task.sleep(for: .milliseconds(350))
        checks["dockReturnsOnDemand"] = NSApp.activationPolicy() == .regular
        return checks
    }

    private static func checkFocusedWindowOption(fixture: NSWindow, delegate: AppDelegate,
                                                 completion: @escaping ([String: Bool]) -> Void) {
        guard let overlays = delegate.overlays else { completion(["focusedWindowOverlaysAvailable": false]); return }
        let originalOption = delegate.preferences.showEffectsOnFocusedWindow
        let second = NSWindow(contentRect: fixture.frame.offsetBy(dx: 50, dy: 40),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        second.title = "Window Weather · focus validation"
        second.isReleasedWhenClosed = false
        second.orderFront(nil)
        fixture.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        delegate.preferences.showEffectsOnFocusedWindow = false
        var checks: [String: Bool] = [:]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let firstID = UInt32(fixture.windowNumber)
            let hidden = overlays.displays.compactMap { $0.view.hiddenFocusedWindow?.id }
            smokeDiagnostics["focusBeforeSwitch"] = focusDiagnostics(expected: firstID, hidden: hidden)
            checks["focusedWindowOffHidesActiveWindow"] = !hidden.isEmpty && hidden.allSatisfy { $0 == firstID }
            checks["focusedWindowOffPreservesSurface"] = overlays.displays.contains {
                $0.view.simulation.surfaces.contains { $0.id == firstID }
            }
            second.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                let secondID = UInt32(second.windowNumber)
                let switched = overlays.displays.compactMap { $0.view.hiddenFocusedWindow?.id }
                smokeDiagnostics["focusAfterSwitch"] = focusDiagnostics(expected: secondID, hidden: switched)
                checks["focusedWindowMaskFollowsKeyWindow"] = !switched.isEmpty && switched.allSatisfy { $0 == secondID }
                delegate.preferences.showEffectsOnFocusedWindow = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    checks["focusedWindowOnRestoresAllEffects"] = overlays.displays.allSatisfy { $0.view.hiddenFocusedWindow == nil }
                    second.close()
                    fixture.makeKeyAndOrderFront(nil)
                    delegate.preferences.showEffectsOnFocusedWindow = originalOption
                    completion(checks)
                }
            }
        }
    }

    private static func focusDiagnostics(expected: UInt32, hidden: [UInt32]) -> [String: Any] {
        let windows = WindowTracker.windows()
        return ["expectedWindowID": expected, "hiddenWindowIDs": hidden,
                "keyWindowID": NSApp.keyWindow?.windowNumber ?? -1,
                "appActive": NSApp.isActive,
                "frontmostPID": NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1,
                "fixturePID": ProcessInfo.processInfo.processIdentifier,
                "trackedFocusedWindowID": WindowTracker.focusedWindowID(in: windows) ?? 0,
                "fixtureWindowOrder": windows.filter { $0.ownerProcessID == ProcessInfo.processInfo.processIdentifier }.map(\.id)]
    }

    private static func checkNativeFullScreen(fixture: NSWindow, delegate: AppDelegate,
                                               completion: @escaping ([String: Bool]) -> Void) {
        guard let overlays = delegate.overlays else { completion(["nativeFullScreenAvailable": false]); return }
        let id = UInt32(fixture.windowNumber)
        transitionFullScreen(fixture, entering: true) { entered in
            guard entered else { completion(["nativeFullScreenEntered": false]); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                overlays.refreshSurfaces()
                recordWindowGeometry(fixture, overlays: overlays, key: "nativeFullScreenGeometry")
                var checks = ["nativeFullScreenEntered": true,
                              "nativeFullScreenOffExcludesSurface": overlays.displays.allSatisfy { !$0.view.simulation.surfaces.contains { $0.id == id } }]
                delegate.preferences.accumulateOnFullScreen = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    checks["nativeFullScreenOnRestoresVisibleSurface"] = overlays.displays.contains {
                        $0.view.simulation.surfaces.contains { $0.id == id && $0.y >= 20 }
                    }
                    delegate.preferences.accumulateOnFullScreen = false
                    transitionFullScreen(fixture, entering: false) { exited in
                        checks["nativeFullScreenExited"] = exited
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { completion(checks) }
                    }
                }
            }
        }
    }

    private static func transitionFullScreen(_ window: NSWindow, entering: Bool,
                                            completion: @escaping (Bool) -> Void) {
        let name: Notification.Name = entering ? NSWindow.didEnterFullScreenNotification : NSWindow.didExitFullScreenNotification
        let diagnosticKey = entering ? "nativeFullScreenEntryCompletion" : "nativeFullScreenExitCompletion"
        // A style-mask change starts during toggleFullScreen; it is not proof
        // that the window server has finished changing Spaces or geometry.
        guard window.styleMask.contains(.fullScreen) != entering else {
            smokeDiagnostics[diagnosticKey] = "unexpectedInitialStyleMask"
            completion(false)
            return
        }
        var observer: NSObjectProtocol?
        var timeout: DispatchWorkItem?
        var completed = false
        func finish(_ success: Bool) {
            guard !completed else { return }
            completed = true
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            timeout?.cancel()
            timeout = nil
            smokeDiagnostics[diagnosticKey] = success ? name.rawValue : "notificationTimeout"
            completion(success)
        }
        // Install first, so even an immediate completion cannot be missed.
        observer = NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { _ in
            finish(true)
        }
        let deadline = DispatchWorkItem { finish(false) }
        timeout = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: deadline)
        window.toggleFullScreen(nil)
    }

    private static func checkDecorativeModes(delegate: AppDelegate, fixtureID: UInt32) -> [String: Bool] {
        guard let overlays = delegate.overlays else { return ["decorativeModesAvailable": false] }
        let previous = delegate.preferences.mode
        var checks: [String: Bool] = [:]
        for mode in WeatherMode.allCases where mode.hasSettledParticles {
            delegate.preferences.mode = mode
            var observedFallingAndSettled = false
            var peakSettledCount = 0
            var restedOnFixture = false
            for display in overlays.displays {
                for _ in 0..<300 {
                    let simulation = display.view.simulation
                    simulation.update(deltaTime: 0.1)
                    peakSettledCount = max(peakSettledCount, simulation.settledParticles.count)
                    // Fireflies can leave an edge before the final sample.
                    if simulation.mode == mode && !simulation.particles.isEmpty && !simulation.settledParticles.isEmpty {
                        observedFallingAndSettled = true
                        if mode == .fireflies && !restedOnFixture {
                            restedOnFixture = simulation.settledParticles.contains { $0.surfaceID == fixtureID }
                        }
                    }
                }
            }
            checks["\(mode.rawValue)FallsAndSettles"] = observedFallingAndSettled
            if mode == .fireflies { checks["firefliesRestOnTestWindow"] = restedOnFixture }
            smokeDiagnostics["\(mode.rawValue)Settling"] = ["peakCount": peakSettledCount,
                "finalCount": overlays.displays.reduce(0) { $0 + $1.view.simulation.settledParticles.count }]
            overlays.clear()
            checks["\(mode.rawValue)ClearRemovesShapes"] = overlays.displays.allSatisfy { $0.view.simulation.settledParticles.isEmpty }
        }
        delegate.preferences.mode = previous
        return checks
    }

    /// Exercises an actual work-area-filling window; dedicated full-screen Space
    /// transitions remain distinct from this geometry/option integration check.
    private static func checkFullScreenOption(fixture: NSWindow, delegate: AppDelegate,
                                              completion: @escaping ([String: Bool]) -> Void) {
        guard let overlays = delegate.overlays, let screen = fixture.screen,
              let display = overlays.displays.first(where: { $0.screen == screen }) else {
            completion(["fullScreenOptionFixtureAvailable": false]); return
        }
        let id = UInt32(fixture.windowNumber)
        var checks = ["fullScreenAccumulationDefaultsOff": !delegate.preferences.accumulateOnFullScreen]
        fixture.setFrame(screen.visibleFrame, display: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            overlays.refreshSurfaces()
            recordWindowGeometry(fixture, overlays: overlays, key: "maximizedGeometry")
            checks["fullScreenOffExcludesWindowAndFloor"] = !display.view.simulation.surfaces.contains { $0.id == id || $0.id == 0 }
            checks["fullScreenWindowRemainsOccluder"] = display.view.windowGeometry.contains { $0.id == id }
            checks["fullScreenOccluderIsSquare"] = display.view.windowGeometry.first { $0.id == id }?.cornerRadius == 0
            delegate.preferences.accumulateOnFullScreen = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                // Let the preference subscription refresh without a direct call.
                checks["fullScreenOnRestoresSurface"] = display.view.simulation.surfaces.contains { $0.id == id }
                for _ in 0..<240 { display.view.simulation.update(deltaTime: 0.1) }
                checks["fullScreenOnAccumulates"] = display.view.simulation.piles.first { $0.surfaceID == id }?.heights.contains { $0 > 0 } ?? false
                delegate.preferences.accumulateOnFullScreen = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    checks["fullScreenOffRemovesExistingAccumulation"] = !display.view.simulation.piles.contains { $0.surfaceID == id || $0.surfaceID == 0 }
                    completion(checks)
                }
            }
        }
    }

    private static func recordWindowGeometry(_ window: NSWindow, overlays: OverlayController, key: String) {
        let id = UInt32(window.windowNumber)
        let windows = WindowTracker.windows()
        smokeDiagnostics[key] = overlays.displays.map { display -> [String: Any] in
            let local = WindowTracker.localWindows(windows, screen: display.screen).first { $0.id == id }
            let frame = display.screen.frame
            let visible = display.screen.visibleFrame
            return ["screen": [frame.minX, frame.minY, frame.width, frame.height],
                    "visible": [visible.minX, visible.minY, visible.width, visible.height],
                    "windowFrame": [window.frame.minX, window.frame.minY, window.frame.width, window.frame.height],
                    "localBounds": local.map { [$0.x, $0.y, $0.width, $0.height] } ?? [],
                    "classified": local.map { WindowTracker.fullScreenPolicy(screen: display.screen).isScreenFilling($0) } ?? false]
        }
    }

    private static func checkDisplayTransfer(fixture: NSWindow, overlays: OverlayController, completion: @escaping (Bool?) -> Void) {
        let center = NSPoint(x: fixture.frame.midX, y: fixture.frame.midY)
        guard let source = overlays.displays.first(where: { $0.screen.frame.contains(center) }),
              let target = overlays.displays.first(where: { $0.screen != source.screen }) else {
            completion(nil) // A single-display host cannot exercise this integration.
            return
        }
        let id = UInt32(fixture.windowNumber)
        overlays.refreshSurfaces()
        // Seed a known pile independently of other apps covering the fixture.
        // The integration under test is its transfer through the real window tracker.
        let seed = WeatherSimulation(width: fixture.frame.width, height: 100, seed: 735)
        seed.setSurfaces([Surface(id: id, x: 0, y: 10, width: fixture.frame.width)])
        seed.intensity = 1
        for _ in 0..<200 { seed.update(deltaTime: 0.1) }
        source.view.simulation.inheritAccumulation(from: seed.piles)
        let before = source.view.simulation.piles.first { $0.surfaceID == id }?.heights.reduce(0, +) ?? 0
        fixture.setFrameOrigin(NSPoint(x: target.screen.visibleFrame.midX - fixture.frame.width / 2,
                                       y: target.screen.visibleFrame.midY - fixture.frame.height / 2))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            overlays.refreshSurfaces()
            let after = target.view.simulation.piles.first { $0.surfaceID == id }?.heights.reduce(0, +) ?? 0
            smokeDiagnostics["displayTransfer"] = ["before": before, "after": after,
                "targetContainsWindowCenter": target.screen.frame.contains(NSPoint(x: fixture.frame.midX, y: fixture.frame.midY))]
            completion(before > 0 && after >= before * 0.9)
        }
    }

    private static func writeSmoke(checks: [String: Bool], output: String, blockedReason: String? = nil) {
        let passed = blockedReason == nil && checks.values.allSatisfy { $0 }
        var object: [String: Any] = [
            "status": blockedReason == nil ? (passed ? "passed" : "failed") : "blocked",
            "passed": passed, "checks": checks,
            "diagnostics": smokeDiagnostics,
            "note": "Synthetic native window + public metadata. Flags verify click-through configuration, not physical mouse interaction."
        ]
        if let blockedReason {
            object["blockedReason"] = blockedReason
        } else {
            object["displayCount"] = NSScreen.screens.count
            object["observedWindowCountAfterFixtureClosed"] = WindowTracker.windows().count
        }
        do {
            let url = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: url)
        } catch { fputs("Smoke report failed: \(error)\n", stderr) }
    }
}
