import AppKit
import WeatherCore

/// Uses the smoke-test preferences and connected screens; never changes display hardware.
enum DisplaySelectionValidation {
    static func run(overlays: OverlayController, completion: @escaping ([String: Bool]) -> Void) {
        var checks = preferenceChecks()
        checks.merge(spaceChangeChecks()) { _, result in result }
        let preferences = overlays.preferences
        let originalIDs = preferences.disabledDisplayIDs
        let originalMode = preferences.mode
        let originalPaused = preferences.paused
        let originalIntensity = preferences.intensity
        let originalSnowman = preferences.showSnowman
        let ids = overlays.displays.map(\.id)
        guard let firstID = ids.first else {
            checks["monitorSelectionHasConnectedDisplay"] = false
            completion(checks)
            return
        }
        checks["monitorIdentifiersDistinctAndStable"] = Set(ids).count == ids.count
            && overlays.displays.allSatisfy { $0.id == DisplayIdentity.key(for: $0.screen) }

        func later(_ action: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: action)
        }
        func finish() {
            preferences.disabledDisplayIDs = originalIDs
            preferences.mode = originalMode
            preferences.intensity = originalIntensity
            preferences.showSnowman = originalSnowman
            preferences.paused = originalPaused
            later { completion(checks) }
        }
        func checkRebuild() {
            // Rebuild exercises the notification's path, not physical unplug/replug.
            let previousPanels = overlays.displays.map(\.panel)
            overlays.rebuildDisplays()
            later {
                checks["monitorUnchangedConfigurationReusesPanels"] = previousPanels == overlays.displays.map(\.panel)
                checks["monitorScreenRebuildRetainsDisabledSelection"] = Set(overlays.displays.map(\.id)) == Set(ids)
                    && overlays.displays.allSatisfy { !preferences.isDisplayEnabled($0.id) && !$0.panel.isVisible && !$0.snowman.panel.isVisible }
                preferences.setDisplayEnabled(true, for: firstID)
                later {
                    checks["monitorReenableRestartsOnlySelectedDisplay"] = overlays.displays.allSatisfy {
                        $0.panel.isVisible == ($0.id == firstID)
                            && ($0.id == firstID ? !$0.view.simulation.particles.isEmpty : $0.view.simulation.particles.isEmpty)
                    }
                    preferences.mode = .snow
                    later {
                        checks["monitorSnowmanRespectsSelectedDisplay"] = overlays.displays.allSatisfy {
                            $0.snowman.panel.isVisible == ($0.id == firstID)
                        }
                        checkPolicies()
                    }
                }
            }
        }
        func checkPolicies() {
            let source = preferences.onBattery
            preferences.setDisplayScale(0.5, for: firstID)
            preferences.hiddenSnowmanIDs.insert(firstID)
            preferences.batteryBehavior = .economical
            preferences.onBattery = true
            later {
                let display = overlays.displays.first { $0.id == firstID }
                checks["displayScaleOnBattery"] = display?.view.simulation.intensity == preferences.intensity * 0.25
                checks["displaySnowmanCanHideAlone"] = display?.snowman.panel.isVisible == false && display?.panel.isVisible == true
                preferences.batteryBehavior = .still
                later {
                    let particles = display?.view.simulation.particles
                    later {
                        checks["batteryFreezesWithoutHiding"] = display?.panel.isVisible == true
                            && particles?.isEmpty == false && particles == display?.view.simulation.particles
                        preferences.batteryBehavior = .pause
                        later {
                            checks["batteryPauseIndependentOfManual"] = display?.panel.isVisible == false && !preferences.paused
                            preferences.pause(.hour)
                            let end = preferences.pauseUntil
                            preferences.onBattery = false
                            later {
                                checks["chargingPreservesManualPause"] = display?.panel.isVisible == false
                                    && end != nil && preferences.pauseUntil == end
                                preferences.batteryBehavior = .unchanged
                                preferences.onBattery = source
                                preferences.setDisplayScale(1, for: firstID)
                                preferences.hiddenSnowmanIDs.remove(firstID)
                                preferences.paused = false
                                finish()
                            }
                        }
                    }
                }
            }
        }
        func checkAllOff() {
            preferences.paused = true
            preferences.disabledDisplayIDs = Set(ids)
            later {
                checks["monitorAllOffHidesPanelsAndSnowmen"] = overlays.displays.allSatisfy {
                    !$0.panel.isVisible && !$0.snowman.panel.isVisible
                }
                preferences.paused = false
                preferences.mode = .rain
                later {
                    checks["monitorResumeAndModeChangeKeepAllOff"] = overlays.displays.allSatisfy {
                        !$0.panel.isVisible && !$0.snowman.panel.isVisible && $0.view.simulation.mode == .rain
                    }
                    let particles = overlays.displays.map { $0.view.simulation.particles }
                    later {
                        checks["monitorAllOffSimulationDoesNotAdvance"] = particles.allSatisfy(\.isEmpty)
                            && overlays.displays.map { $0.view.simulation.particles } == particles
                        checkRebuild()
                    }
                }
            }
        }
        func selectOnly(_ index: Int) {
            guard index < ids.count else { checkAllOff(); return }
            let selected = ids[index]
            preferences.disabledDisplayIDs = Set(ids.filter { $0 != selected })
            later {
                checks["monitorOnlyDisplay\(index + 1)ShowsEffects"] = overlays.displays.allSatisfy {
                    $0.panel.isVisible == ($0.id == selected)
                        && $0.snowman.panel.isVisible == ($0.id == selected)
                }
                selectOnly(index + 1)
            }
        }

        preferences.disabledDisplayIDs = []
        preferences.mode = .snow
        preferences.intensity = 1
        preferences.showSnowman = true
        preferences.paused = false
        later {
            checks["monitorDefaultSelectionShowsEveryDisplay"] = overlays.displays.allSatisfy { $0.panel.isVisible }
            guard let first = overlays.displays.first(where: { $0.id == firstID }) else {
                checks["monitorSelectionHasConnectedDisplay"] = false
                finish()
                return
            }
            // Seed real simulation state so disabling must remove more than an empty panel.
            for _ in 0..<300 { first.view.simulation.update(deltaTime: 0.1) }
            checks["monitorDisabledFixtureHadParticles"] = !first.view.simulation.particles.isEmpty
            preferences.setDisplayEnabled(false, for: firstID)
            later {
                let simulation = first.view.simulation
                checks["monitorDisableHidesPanelAndSnowman"] = !first.panel.isVisible && !first.snowman.panel.isVisible
                checks["monitorDisableClearsAllWeatherState"] = simulation.particles.isEmpty
                    && simulation.piles.isEmpty && simulation.surfaces.isEmpty
                    && simulation.splashes.isEmpty && simulation.settledParticles.isEmpty
                let particles = simulation.particles, piles = simulation.piles
                let splashes = simulation.splashes, settled = simulation.settledParticles
                let activeBefore = overlays.displays.filter { $0.id != firstID }.map { $0.view.simulation.particles }
                later {
                    checks["monitorDisabledSimulationDoesNotAdvance"] = simulation.particles == particles
                        && simulation.piles == piles && simulation.splashes == splashes && simulation.settledParticles == settled
                    if !activeBefore.isEmpty {
                        let unchanged = overlays.displays.filter { $0.id != firstID }
                            .map { $0.view.simulation.particles } == activeBefore
                        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                            checks["monitorOtherDisplaysStayStill"] = unchanged && activeBefore.allSatisfy { !$0.isEmpty }
                        } else {
                            checks["monitorOtherDisplaysKeepAnimating"] = !unchanged
                        }
                    }
                    selectOnly(0)
                }
            }
        }
    }

    private static func spaceChangeChecks() -> [String: Bool] {
        let view = WeatherView(frame: NSRect(x: 0, y: 0, width: 240, height: 140))
        let simulation = view.simulation
        let windows = [WindowGeometry(id: 11, x: 30, y: 70, width: 60, height: 60),
                       WindowGeometry(id: 12, x: 120, y: 64, width: 60, height: 60)]
        view.windowGeometry = windows
        let surfaces = windows.map { Surface(id: $0.id, x: $0.x, y: $0.y, width: $0.width) }
            + [Surface(id: 0, x: 0, y: 139, width: 240)]
        simulation.setSurfaces(surfaces)
        for _ in 0..<450 { simulation.update(deltaTime: 0.1) }
        let piles = simulation.piles
        var checks = ["spaceFixtureHasWindowAndFloorSnow": piles.allSatisfy { $0.heights.contains { $0 > 0 } }]
        var reordered = Array(windows.reversed())
        reordered[0].x += 10
        OverlayController.resetFloorIfWindowsChanged(in: view, to: reordered)
        checks["spaceNotificationPreservesOtherDisplaysFloorAndWindows"] = simulation.piles == piles
        OverlayController.resetFloorIfWindowsChanged(in: view, to: [windows[0]])
        simulation.setSurfaces(surfaces.filter { $0.id != 12 })
        checks["spaceChangeResetsOnlyChangedFloor"] = simulation.piles.first { $0.surfaceID == 0 }?
            .heights.allSatisfy { $0 == 0 } == true
        checks["spaceChangeRetainsSharedWindowAndDropsDepartedWindow"] = simulation.piles.first { $0.surfaceID == 11 }
            == piles.first { $0.surfaceID == 11 } && !simulation.piles.contains { $0.surfaceID == 12 }
        return checks
    }

    private static func preferenceChecks() -> [String: Bool] {
        let name = "org.windowweather.display-selection-validation.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = Preferences(defaults: defaults)
        var checks = ["monitorPreferenceDefaultsToAllEnabled": preferences.disabledDisplayIDs.isEmpty
            && preferences.isDisplayEnabled("display-a")]
        let frames = [CGRect(x: 0, y: 0, width: 1200, height: 800),
                      CGRect(x: -800, y: 0, width: 800, height: 800),
                      CGRect(x: 0, y: 800, width: 1200, height: 400),
                      CGRect(x: 0, y: -800, width: 1200, height: 800)]
        let size = CGSize(width: 300, height: 200)
        checks["monitorMapPreservesScaleAndInvertsVerticalAxis"] = DisplayMap.layout(frames, in: size) == [
            CGRect(x: 130, y: 40, width: 120, height: 80), CGRect(x: 50, y: 40, width: 80, height: 80),
            CGRect(x: 130, y: 0, width: 120, height: 40), CGRect(x: 130, y: 120, width: 120, height: 80)
        ]
        checks["monitorMapHandlesEmptyLayout"] = DisplayMap.layout([], in: size).isEmpty
            && DisplayMap.layout(frames, in: .zero).isEmpty
        preferences.setDisplayEnabled(false, for: "display-a")
        preferences.setDisplayEnabled(false, for: "disconnected-display")
        let restored = Preferences(defaults: defaults)
        checks["monitorSelectionSurvivesPreferenceReload"] = !restored.isDisplayEnabled("display-a")
        checks["monitorNewDisplayDefaultsEnabled"] = restored.isDisplayEnabled("new-display")
        restored.setDisplayEnabled(true, for: "display-a")
        let reenabled = Preferences(defaults: defaults)
        checks["monitorReenabledSelectionPersists"] = reenabled.isDisplayEnabled("display-a")
        checks["monitorDisconnectedSelectionIsRetained"] = !reenabled.isDisplayEnabled("disconnected-display")
        restored.setSnowmanPosition(SnowmanPosition(x: 0.3, y: 0.7), for: "display-a")
        restored.setDisplayEnabled(false, for: "display-a")
        checks["monitorSelectionPreservesWeatherAndSnowmanSettings"] = restored.mode == .snow
            && restored.accumulation && restored.showSnowman
            && Preferences(defaults: defaults).snowmanPosition(for: "display-a") == SnowmanPosition(x: 0.3, y: 0.7)
        return checks
    }
}
