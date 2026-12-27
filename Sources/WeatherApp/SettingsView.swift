import SwiftUI
import UniformTypeIdentifiers
import WeatherCore

enum SettingsPane: Int, CaseIterable {
    case effects, displays, weather, general

    var title: String {
        switch self {
        case .effects: String(localized: "Effects")
        case .displays: String(localized: "Displays")
        case .weather: String(localized: "Live Weather", table: "LiveWeather")
        case .general: String(localized: "General")
        }
    }

    var symbol: String {
        switch self {
        case .effects: "cloud.sun"
        case .displays: "display.2"
        case .weather: "cloud.sun.rain"
        case .general: "gearshape"
        }
    }
}

struct SettingsView: View {
    static let panelWidth: CGFloat = 524
    let pane: SettingsPane
    @ObservedObject var preferences: Preferences
    @ObservedObject var updater: AppUpdater
    @ObservedObject var weather: LiveWeatherService
    @ObservedObject var login: LoginItemService
    @ObservedObject var shortcuts: GlobalShortcutService
    var rendersSnapshot = false
    let selectScene: (ScenePreset) -> Void
    let selectMode: (WeatherMode) -> Void
    let clear: () -> Void
    @State private var screens = NSScreen.screens
    @State private var availableApps: [ApplicationChoice] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var hasSelectedDisplay: Bool {
        screens.contains { preferences.isDisplayEnabled(DisplayIdentity.key(for: $0)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch pane {
                    case .effects:
                        preview
                        effectGrid
                        ScenePicker(preferences: preferences, apply: selectScene)
                        windSettings
                        accumulationSettings
                    case .displays:
                        displaySettings
                        visibilitySettings
                        excludedAppSettings
                    case .weather:
                        LiveWeatherSettingsView(service: weather, enabled: $preferences.liveWeatherEnabled,
                                                city: $preferences.weatherCity, fallback: $preferences.fairWeatherMode,
                                                options: $preferences.weatherOptions)
                    case .general:
                        desktopSettings
                        about
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            footer.padding(.horizontal, 16).padding(.vertical, 10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toggleStyle(.switch)
        .frame(minWidth: 420, idealWidth: Self.panelWidth, maxWidth: .infinity,
               minHeight: 320, idealHeight: 740, maxHeight: .infinity)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }

    private var preview: some View {
        GeometryReader { proxy in
            DemoView(mode: preferences.mode, contrast: preferences.effectContrast, battery: preferences.activeBatteryBehavior,
                     size: proxy.size, intensity: preferences.scene.intensity,
                     wind: preferences.scene.effectiveWind, accumulation: preferences.scene.accumulation,
                     showEffectsOnFocusedWindow: preferences.showEffectsOnFocusedWindow,
                     showSnowman: preferences.scene.showSnowman, snowmanAppearance: preferences.scene.snowmanAppearance,
                     movementReactionEnabled: preferences.scene.movementReactionEnabled,
                     paused: preferences.paused, clearVersion: preferences.clearVersion)
        }
        .frame(height: 152)
        .overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Preview").font(.caption).foregroundStyle(.white.opacity(0.86))
                Text(preferences.mode.title).font(.title2.weight(.semibold)).foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.8), radius: 2)
            .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview")
        .accessibilityValue(preferences.mode.title)
    }

    private var effectGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(WeatherMode.allCases, id: \.self) { mode in
                let selected = preferences.mode == mode
                Button { selectMode(mode) } label: {
                    VStack(spacing: 5) {
                        Image(systemName: mode.symbol)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(contrast == .increased ? Color.primary : Color(nsColor: mode.accent))
                            .font(.title2).frame(height: 23)
                        Text(mode.title).font(.callout.weight(selected ? .semibold : .regular))
                            .lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 4)
                    }
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .background(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.045),
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(contrast == .increased ? Color.primary : Color.accentColor,
                                          lineWidth: selected ? 2 : (contrast == .increased ? 1 : 0))
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                                .padding(6).accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: preferences.mode)
    }

    private var windSettings: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Effect contrast", selection: $preferences.effectContrast) {
                    Text("Standard").tag(EffectContrast.standard)
                    Text("Light backgrounds").tag(EffectContrast.bright)
                    Text("High contrast").tag(EffectContrast.high)
                }.pickerStyle(.segmented)
                if preferences.adjustments != .init() {
                    Text("Live Weather controls the dimmed sliders and direction.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if preferences.temporaryScene != nil {
                    Text("This scene and changes to it last until Live Weather resumes.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                percentage("Intensity", value: $preferences.scene.intensity)
                    .disabled(preferences.adjustments.intensity != nil)
                HStack(spacing: 12) {
                    Text("Wind").frame(minWidth: 68, alignment: .leading)
                    Picker("Wind", selection: $preferences.scene.wind) {
                        Text("← Left").tag(-1.0)
                        Text("None").tag(0.0)
                        Text("Right →").tag(1.0)
                    }
                    .disabled(preferences.adjustments.wind != nil)
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
                    .padding(.trailing, 52)
                }
                percentage("Strength", value: preferences.adjustments.wind != nil && preferences.adjustments.windStrength == nil
                           ? $preferences.windStrength : $preferences.scene.windStrength)
                    .disabled(preferences.scene.wind == 0 || preferences.adjustments.windStrength != nil)
                    .help("Choose None to stop the wind. Choose a direction to restore the previous strength.")
            }
            .frame(maxWidth: .infinity)
            .padding(9)
        }
    }

    private func percentage(_ title: LocalizedStringKey, value: Binding<Double>) -> some View {
        HStack(spacing: 12) {
            Text(title).frame(minWidth: 68, alignment: .leading)
            Slider(value: value, in: 0...1) { Text(title) }.labelsHidden().frame(maxWidth: .infinity)
                .accessibilityValue(Text(value.wrappedValue, format: .percent.precision(.fractionLength(0))))
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 40, alignment: .trailing)
        }
    }

    private var accumulationSettings: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 11) {
                Toggle(isOn: $preferences.scene.accumulation) {
                    Text(preferences.mode.accumulationLabel).frame(maxWidth: .infinity, alignment: .leading)
                }
                if [.snow, .autumn, .cherryBlossom].contains(preferences.mode) {
                    Divider()
                    switchRow("React to window movement and wind", isOn: $preferences.scene.movementReactionEnabled)
                        .disabled(!preferences.scene.accumulation)
                        .help("Moving a window shakes snow loose. Strong winds lift leaves and petals back into the air.")
                }
                if preferences.mode == .snow {
                    Divider()
                    switchRow("Show Snowman", isOn: $preferences.scene.showSnowman)
                        .help("Show a snowman when Snow is selected. You can drag it to a new position.")
                    if preferences.scene.showSnowman { snowmanSettings }
                }
            }.padding(9)
        }
    }

    private func switchRow(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
    }

    private var displaySettings: some View {
        GroupBox("Displays") {
            VStack(alignment: .leading, spacing: 12) {
                DisplayMap(screens: screens, preferences: preferences)
                ForEach(Array(screens.enumerated()), id: \.element) { index, screen in
                    let id = DisplayIdentity.key(for: screen)
                    if index > 0 { Divider() }
                    Toggle(isOn: Binding(
                        get: { preferences.isDisplayEnabled(DisplayIdentity.key(for: screen)) },
                        set: { preferences.setDisplayEnabled($0, for: DisplayIdentity.key(for: screen)) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(index + 1). \(screen.localizedName)")
                            Text(displayDetails(screen, primary: index == 0))
                                .font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if preferences.isDisplayEnabled(id) {
                        percentage("Intensity scale", value: Binding(
                            get: { preferences.displayScales[id] ?? 1 },
                            set: { preferences.setDisplayScale($0, for: id) }))
                        switchRow("Allow snowman on this display", isOn: Binding(
                            get: { preferences.allowsSnowman(on: id) },
                            set: { show in
                                if show { preferences.hiddenSnowmanIDs.remove(id) }
                                else { preferences.hiddenSnowmanIDs.insert(id) }
                            }))
                    }
                }
                Text(hasSelectedDisplay
                     ? String(localized: "Effects and the snowman appear only on the displays you select.")
                     : String(localized: "Select a display to show effects."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(9)
        }
    }

    private var visibilitySettings: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                switchRow("Accumulate on full-screen windows", isOn: $preferences.accumulateOnFullScreen)
                    .disabled(!preferences.scene.accumulation)
                    .help("Let effects settle on full-screen and maximized windows.")
                Divider()
                switchRow("Show effects on the active window", isOn: $preferences.showEffectsOnFocusedWindow)
                    .help("This applies to all effects. Anything that has settled stays in place while hidden.")
                Text("Turn this off to hide effects on and above the window you’re using.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(9)
        }
    }

    @ViewBuilder private var footer: some View {
        if #available(macOS 26.0, *), !reduceTransparency, contrast == .standard, !rendersSnapshot {
            controls.glassEffect(.regular, in: .rect(cornerRadius: 18))
        } else {
            controls.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(contrast == .increased ? 0.8 : 0.16)))
        }
    }

    private var pauseMenu: some View {
        Menu("Hide effects") {
            ForEach(PauseLength.allCases, id: \.self) { duration in
                Button(duration.title) { preferences.pause(duration) }
            }
        }.fixedSize()
    }

    private var controls: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Label(statusText, systemImage: preferences.paused ? "pause.circle.fill" : (hasSelectedDisplay ? "checkmark.circle.fill" : "display"))
                    .font(.callout.weight(.medium))
                if let end = preferences.pauseUntil {
                    Text(String(localized: "Effects return at \(end.formatted(date: .omitted, time: .shortened))"))
                } else if let end = weather.manualUntil, !preferences.paused {
                    Text(String(localized: "Live Weather resumes at \(end.formatted(date: .omitted, time: .shortened))"))
                } else {
                    Text(String(localized: "Version \(AppIdentity.version)"))
                }
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                Button(action: clear) { Label("Clear Accumulation", systemImage: "eraser") }.fixedSize()
                Button(action: clear) { Label("Clear Accumulation", systemImage: "eraser") }
                    .labelStyle(.iconOnly).fixedSize()
            }
            .help("Clear Accumulation")
            Button {
                preferences.paused.toggle()
            } label: {
                Label(preferences.paused ? String(localized: "Resume") : String(localized: "Pause"),
                      systemImage: preferences.paused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.borderedProminent).fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }


    private var about: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(AppIdentity.displayName).font(.headline)
                    Spacer()
                    Text(String(localized: "Version \(AppIdentity.version)")).foregroundStyle(.secondary)
                }
#if APP_STORE
                Text("Updates are managed by the App Store.").font(.callout)
                Text("No account needed. Effects work offline.\nLive Weather requires internet access.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Link("Privacy Policy", destination: AppIdentity.documentURL("PRIVACY"))
                    Link("Help & Support", destination: AppIdentity.documentURL("SUPPORT"))
                }
#else
                switchRow("Automatically check for updates", isOn: Binding(
                    get: { updater.automaticallyChecksForUpdates }, set: updater.setAutomaticallyChecksForUpdates))
                    .disabled(!updater.isConfigured)
                Text(updater.isConfigured
                     ? String(localized: "Checks once a day. You choose when to install each update.")
                     : String(localized: "Update checks are unavailable in this build."))
                    .font(.caption).foregroundStyle(.secondary)
                Button("Check for Updates…", action: updater.checkForUpdates)
                    .disabled(!updater.canCheckForUpdates)
                Text("No account needed. Effects work offline.\nLive Weather and updates require internet access.")
                    .font(.caption).foregroundStyle(.secondary)
#endif
            }.padding(9)
        }
    }

    private var statusText: String {
        if !hasSelectedDisplay { return String(localized: "No displays selected") }
        if preferences.paused { return String(localized: "Paused") }
        if preferences.activeBatteryBehavior == .pause { return String(localized: "Paused on battery") }
        let count = preferences.detectedWindows
        return count == 1 ? String(localized: "Following 1 window") : String(localized: "Following \(count) windows")
    }

    private var snowmanSettings: some View {
        DisclosureGroup("Customize Snowman") {
            VStack(spacing: 10) {
                Picker("Hat", selection: $preferences.scene.snowmanAppearance.hat) {
                    ForEach(SnowmanColor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Scarf", selection: $preferences.scene.snowmanAppearance.scarf) {
                    ForEach(SnowmanColor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                HStack {
                    Text("Size")
                    Slider(value: $preferences.scene.snowmanAppearance.scale, in: 0.6...1.5).accessibilityLabel("Size")
                    Text("\(Int(preferences.scene.snowmanAppearance.scale * 100))%")
                        .monospacedDigit().frame(width: 42, alignment: .trailing)
                }
                SnowmanPositionEditor(preferences: preferences, screens: screens)
            }.padding(.vertical, 5)
        }
    }

    private var excludedAppSettings: some View {
        GroupBox("Excluded Apps") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Hide effects on and above windows from these apps.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(preferences.excludedApplications.keys.sorted(), id: \.self) { id in
                    HStack {
                        Text(preferences.excludedApplications[id] ?? id).lineLimit(1)
                        Spacer()
                        Button { preferences.excludedApplications.removeValue(forKey: id) } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.borderless).accessibilityLabel(String(localized: "Remove \(preferences.excludedApplications[id] ?? id) from excluded apps"))
                    }
                }
                HStack {
                    Menu("Add Running App") {
                        ForEach(availableApps) { app in
                            Button(app.name) { preferences.excludedApplications[app.id] = app.name }
                                .disabled(preferences.excludedApplications[app.id] != nil)
                        }
                        Divider()
                        Button("Refresh List", action: refreshApps)
                    }
                    Button("Choose App…", action: chooseApplication)
                }.controlSize(.small)
            }.padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear(perform: refreshApps)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refreshApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in refreshApps() }
    }

    private var desktopSettings: some View {
        GroupBox("Quick Controls & Startup") {
            VStack(alignment: .leading, spacing: 12) {
                switchRow("Use a keyboard shortcut to hide or show effects", isOn: Binding(
                    get: { preferences.globalShortcutEnabled },
                    set: { shortcuts.apply(enabled: $0, shortcut: preferences.globalShortcut, to: preferences) }))

                Picker("Keyboard Shortcut", selection: Binding(
                    get: { preferences.globalShortcut },
                    set: { shortcuts.apply(enabled: preferences.globalShortcutEnabled, shortcut: $0, to: preferences) })) {
                    ForEach(GlobalShortcut.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if let error = shortcuts.error { Text(error).font(.caption).foregroundStyle(.orange) }
                HStack {
                    pauseMenu
                    if preferences.paused {
                        Button("Show Now") { preferences.paused = false }
                    }
                }.controlSize(.small)
                Picker("On battery", selection: $preferences.batteryBehavior) {
                    ForEach(BatteryBehavior.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if #available(macOS 27.3, *) {
                    switchRow("Show time remaining in Live Activities", isOn: $preferences.showsLiveActivity)

                    Text("See when effects will return or Live Weather will resume. You can also add Window Weather to Control Center.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Text("Search for “Window Weather” in Shortcuts to change, hide, or show effects.")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                switchRow("Open at login", isOn: Binding(get: { login.enabled }, set: { enabled in
                    if login.setEnabled(enabled), enabled { preferences.showSettingsOnLaunch = false }
                }))
                switchRow("Show settings at launch", isOn: $preferences.showSettingsOnLaunch)
                Text("When you enable Open at login, settings stay closed at launch. Reopen them from the Dock or menu bar.")
                    .font(.caption).foregroundStyle(.secondary)
                if login.needsApproval { Button("Allow in System Settings", action: login.openSettings) }
                if let error = login.error { Text(error).font(.caption).foregroundStyle(.orange) }
            }.padding(9)
        }.onAppear { login.refresh() }
    }

    private func refreshApps() {
        var apps: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { continue }
            apps[id] = app.localizedName ?? id
        }
        availableApps = apps.map { ApplicationChoice(id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Add")
        panel.begin { response in
            guard response == .OK, let url = panel.url, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? url.deletingPathExtension().lastPathComponent
            preferences.excludedApplications[id] = name
        }
    }

    private func displayDetails(_ screen: NSScreen, primary: Bool) -> String {
        let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let resolution = "\(CGDisplayPixelsWide(number)) × \(CGDisplayPixelsHigh(number))"
        return primary ? String(localized: "\(resolution) · Main display") : resolution
    }
}

private struct ApplicationChoice: Identifiable { let id: String; let name: String }

private struct DemoView: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let mode: WeatherMode
    let contrast: EffectContrast
    let battery: BatteryBehavior
    let size: CGSize
    let intensity: Double
    let wind: Double
    let accumulation: Bool
    let showEffectsOnFocusedWindow: Bool
    let showSnowman: Bool
    let snowmanAppearance: SnowmanAppearance
    let movementReactionEnabled: Bool
    let paused: Bool
    let clearVersion: Int

    func makeNSView(context: Context) -> PreviewWeatherView {
        let view = PreviewWeatherView(frame: CGRect(origin: .zero, size: size))
        view.demoBackground = true
        return view
    }

    func updateNSView(_ view: PreviewWeatherView, context: Context) {
        view.effectContrast = contrast
        view.configureScene(size: size, hideFront: !showEffectsOnFocusedWindow)
        view.simulation.movementReactionEnabled = movementReactionEnabled
        view.applyWeather(mode: mode, intensity: intensity * (battery == .economical ? 0.5 : 1),
                          wind: wind, accumulation: accumulation, paused: paused || battery == .pause,
                          reduceMotion: reduceMotion || battery == .still, clearVersion: clearVersion)
        view.snowmanAppearance = snowmanAppearance
        if view.showSnowman != showSnowman {
            view.showSnowman = showSnowman
            view.needsDisplay = true
        }
    }

    static func dismantleNSView(_ view: PreviewWeatherView, coordinator: ()) { view.paused = true }
}

final class PreviewWeatherView: WeatherView {
    private var lastClearVersion: Int?

    func applyWeather(mode: WeatherMode, intensity: Double, wind: Double, accumulation: Bool,
                      paused: Bool, reduceMotion: Bool, clearVersion: Int) {
        let first = lastClearVersion == nil
        let changed = simulation.intensity != intensity || simulation.wind != wind
            || simulation.accumulationEnabled != accumulation
        let redraw = first || simulation.mode != mode || (reduceMotion && changed)
        let animate = !paused && !reduceMotion && !first
        transition(to: mode, animated: animate)
        simulation.intensity = intensity
        simulation.setWind(wind, animated: animate)
        if simulation.accumulationEnabled != accumulation { finishTransition() }
        simulation.accumulationEnabled = accumulation
        if redraw {
            simulation.reset()
            for _ in 0..<240 { simulation.update(deltaTime: 0.1) }
        }
        if !first && lastClearVersion != clearVersion {
            finishTransition()
            simulation.clearAccumulation()
        }
        self.paused = paused || reduceMotion
        if redraw || self.paused || lastClearVersion != clearVersion { needsDisplay = true }
        lastClearVersion = clearVersion
    }

    func configureScene(size: CGSize, hideFront: Bool) {
        let w = size.width, h = size.height
        guard w >= 1, h >= 1 else { return }
        let front = Surface(id: 2, x: w * 0.56, y: h * 0.46, width: w * 0.37,
                            cornerRadius: WindowTracker.estimatedCornerRadius)
        if simulation.width != w || simulation.height != h || simulation.surfaces.isEmpty {
            simulation.resize(width: w, height: h)
            simulation.setSurfaces([
                Surface(id: 1, x: w * 0.07, y: h * 0.65, width: w * 0.43, cornerRadius: front.cornerRadius),
                front, Surface(id: 0, x: 0, y: h - 1, width: w)
            ])
            needsDisplay = true
        }
        let mask = hideFront ? WindowGeometry(id: front.id, x: front.x, y: front.y,
                                             width: front.width, height: h - front.y) : nil
        if mask != hiddenFocusedWindow { hiddenFocusedWindow = mask; needsDisplay = true }
    }

    var paused = true { didSet { if paused != oldValue { updateAnimation() } } }
    private(set) var animationTimer: Timer?
    private static let stopNotifications = [NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification]
    private static let visibilityNotifications = [NSWindow.didChangeOcclusionStateNotification,
                                                 NSWindow.didBecomeKeyNotification,
                                                 NSWindow.didDeminiaturizeNotification]

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window {
            for name in Self.visibilityNotifications + Self.stopNotifications {
                NotificationCenter.default.removeObserver(self, name: name, object: window)
            }
        }
        stopAnimation()
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        for name in Self.visibilityNotifications {
            NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged(_:)), name: name, object: window)
        }
        for name in Self.stopNotifications {
            NotificationCenter.default.addObserver(self, selector: #selector(stopAnimation(_:)), name: name, object: window)
        }
        updateAnimation()
    }

    override func viewDidHide() {
        super.viewDidHide()
        stopAnimation()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        updateAnimation()
    }

    @objc private func windowVisibilityChanged(_ notification: Notification) {
        // Reopening can post the notification before orderFront finishes.
        DispatchQueue.main.async { [weak self] in self?.updateAnimation() }
    }

    private func updateAnimation() {
        guard !paused, !isHiddenOrHasHiddenAncestor, let window, window.isVisible, !window.isMiniaturized,
              window.occlusionState.contains(.visible) else { stopAnimation(); return }
        guard animationTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 24.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.simulation.update(deltaTime: 1.0 / 24.0)
            self.needsDisplay = true
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    @objc private func stopAnimation(_ notification: Notification? = nil) {
        animationTimer?.invalidate()
        animationTimer = nil
    }

    deinit { animationTimer?.invalidate() }
}
