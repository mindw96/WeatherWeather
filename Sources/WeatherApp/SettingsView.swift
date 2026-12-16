import SwiftUI
import UniformTypeIdentifiers
import WeatherCore

struct SettingsView: View {
    static let panelWidth: CGFloat = AppIdentity.usesKorean ? 450 : 504
    @ObservedObject var preferences: Preferences
    @ObservedObject var updater: AppUpdater
    @ObservedObject var weather: LiveWeatherService
    @ObservedObject var login: LoginItemService
    @ObservedObject var shortcuts: GlobalShortcutService
    let selectMode: (WeatherMode) -> Void
    let clear: () -> Void
    @State private var screens = NSScreen.screens
    @State private var availableApps: [ApplicationChoice] = []

    private var hasSelectedDisplay: Bool {
        screens.contains { preferences.isDisplayEnabled(DisplayIdentity.key(for: $0)) }
    }

    var body: some View {
        ScrollView {
            content.padding(24)
        }
        .padding(.bottom, 24)
        .frame(width: Self.panelWidth, height: min(820, max(320, (screens.map { $0.visibleFrame.height }.min() ?? 900) - 100)))
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottomTrailing) {
            Text(String(localized: "Version \(AppIdentity.version)"))
                .font(.caption).foregroundStyle(.secondary)
                .padding(.trailing, 24).padding(.bottom, 6)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                Text(AppIdentity.displayName).font(.system(size: 26, weight: .semibold, design: .rounded))
                Spacer()
                Image(systemName: preferences.mode.symbol)
                    .font(.system(size: 30)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color(nsColor: preferences.mode.accent))
            }

            DemoView(mode: preferences.mode, intensity: preferences.intensity, wind: preferences.effectiveWind, accumulation: preferences.accumulation, showEffectsOnFocusedWindow: preferences.showEffectsOnFocusedWindow, showSnowman: preferences.showSnowman, snowmanAppearance: preferences.snowmanAppearance, movementReactionEnabled: preferences.movementReactionEnabled, paused: preferences.paused, clearVersion: preferences.clearVersion)
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    Text("Preview").font(.caption2).foregroundStyle(.white.opacity(0.5)).padding(10)
                }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 6) {
                ForEach(WeatherMode.allCases, id: \.self) { mode in
                    Toggle(isOn: Binding(
                        get: { preferences.mode == mode },
                        set: { if $0 { selectMode(mode) } }
                    )) {
                        Label(mode.title, systemImage: mode.symbol)
                            .lineLimit(1).minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity)
                    }
                    .toggleStyle(.button)
                    .tint(Color(nsColor: mode.accent))
                }
            }

            GroupBox("Displays") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(screens.enumerated()), id: \.element) { index, screen in
                        Toggle(isOn: Binding(
                            get: { preferences.isDisplayEnabled(DisplayIdentity.key(for: screen)) },
                            set: { preferences.setDisplayEnabled($0, for: DisplayIdentity.key(for: screen)) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(index + 1). \(screen.localizedName)")
                                    .lineLimit(1)
                                Text(displayDetails(screen, primary: index == 0))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .help(screen.localizedName)
                    }
                    Text(hasSelectedDisplay
                         ? String(localized: "Effects and the snowman appear only on the displays you select.")
                         : String(localized: "Select a display to show effects."))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 15) {
                HStack {
                    Text("Intensity").frame(width: 72, alignment: .leading)
                    Slider(value: $preferences.intensity, in: 0...1).accessibilityLabel("Intensity")
                    Text("\(Int(preferences.intensity * 100))%")
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                }
                HStack {
                    Text("Wind").frame(width: 72, alignment: .leading)
                    Picker("Wind", selection: $preferences.wind) {
                        Text("← Left").tag(-1.0)
                        Text("None").tag(0.0)
                        Text("Right →").tag(1.0)
                    }.pickerStyle(.segmented).labelsHidden()
                }
                HStack {
                    Text("Strength").frame(width: 72, alignment: .leading)
                    Slider(value: $preferences.windStrength, in: 0...1).accessibilityLabel("Strength")
                    Text("\(Int(preferences.windStrength * 100))%")
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
                }
                .disabled(preferences.wind == 0)
                .help("Choose None to stop the wind. Choose a direction to restore the previous strength.")
                Toggle("React to window movement and wind", isOn: $preferences.movementReactionEnabled)
                    .toggleStyle(.switch)
                    .help("Moving a window shakes snow loose. Strong winds lift leaves and petals back into the air.")
                Toggle(preferences.mode.accumulationLabel, isOn: $preferences.accumulation)
                    .toggleStyle(.switch)
                Toggle("Show Snowman", isOn: $preferences.showSnowman)
                    .toggleStyle(.switch)
                    .disabled(preferences.mode != .snow)
                    .help("Show a snowman when Snow is selected. You can drag it to a new position.")
                Toggle("Accumulate on full-screen windows", isOn: $preferences.accumulateOnFullScreen)
                    .toggleStyle(.switch)
                    .disabled(!preferences.accumulation)
                    .help("Let effects settle on full-screen and maximized windows.")
                VStack(alignment: .leading, spacing: 5) {
                    Toggle("Show effects on the active window", isOn: $preferences.showEffectsOnFocusedWindow)
                        .toggleStyle(.switch)
                        .help("This applies to all effects. Anything that has settled stays in place while hidden.")
                    Text("Turn this off to hide effects on and above the window you’re using.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            snowmanSettings
            excludedAppSettings
            desktopSettings
            LiveWeatherSettingsView(service: weather, enabled: $preferences.liveWeatherEnabled,
                                    city: $preferences.weatherCity, fallback: $preferences.fairWeatherMode)

            Divider()
            HStack {
                Circle().fill(preferences.paused || !hasSelectedDisplay ? .orange : .mint).frame(width: 7, height: 7)
                Text(statusText)
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear Accumulation", action: clear).controlSize(.small)
            }
            HStack {
#if APP_STORE
                Text("No account needed. Effects work offline.\nLive Weather requires internet access.")
                    .font(.caption).foregroundStyle(.secondary).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
#else
                Text("No account needed. Effects work offline.\nLive Weather and updates require internet access.")
                    .font(.caption).foregroundStyle(.secondary).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
#endif
                Spacer()
                Button {
                    preferences.paused.toggle()
                } label: {
                    Label(preferences.paused ? String(localized: "Resume") : String(localized: "Pause"), systemImage: preferences.paused ? "play.fill" : "pause.fill")
                }.buttonStyle(.borderedProminent).tint(.teal)
            }
            if let until = preferences.pauseUntil {
                Text(String(localized: "Effects resume at \(until.formatted(date: .omitted, time: .shortened))."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Divider()
#if APP_STORE
            Text("Updates are managed by the App Store.")
                .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Link("Privacy Policy", destination: AppIdentity.documentURL("PRIVACY"))
                    Link("Help & Support", destination: AppIdentity.documentURL("SUPPORT"))
                }.font(.caption)
                .fixedSize(horizontal: false, vertical: true)
#else
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Toggle("Automatically check for updates", isOn: Binding(
                        get: { updater.automaticallyChecksForUpdates },
                        set: updater.setAutomaticallyChecksForUpdates
                    ))
                    .toggleStyle(.switch)
                    .disabled(!updater.isConfigured)
                    Spacer()
                    Button("Check for Updates…", action: updater.checkForUpdates)
                        .controlSize(.small)
                        .disabled(!updater.canCheckForUpdates)
                }
                Text(updater.isConfigured
                     ? String(localized: "Checks once a day. You choose when to install each update.")
                     : String(localized: "Update checks are unavailable in this build."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
#endif
        }
    }

    private var statusText: String {
        if !hasSelectedDisplay { return String(localized: "No displays selected") }
        if preferences.paused { return String(localized: "Paused") }
        let count = preferences.detectedWindows
        return count == 1 ? String(localized: "Following 1 window") : String(localized: "Following \(count) windows")
    }

    private var snowmanSettings: some View {
        GroupBox("Customize Snowman") {
            VStack(spacing: 10) {
                Picker("Hat", selection: $preferences.snowmanAppearance.hat) {
                    ForEach(SnowmanColor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Scarf", selection: $preferences.snowmanAppearance.scarf) {
                    ForEach(SnowmanColor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                HStack {
                    Text("Size")
                    Slider(value: $preferences.snowmanAppearance.scale, in: 0.6...1.5).accessibilityLabel("Size")
                    Text("\(Int(preferences.snowmanAppearance.scale * 100))%")
                        .monospacedDigit().frame(width: 42, alignment: .trailing)
                }
                SnowmanPositionEditor(preferences: preferences, screens: screens)
            }.padding(.vertical, 5)
        }.disabled(preferences.mode != .snow || !preferences.showSnowman)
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
                Toggle("Use a keyboard shortcut to hide or show effects", isOn: $preferences.globalShortcutEnabled)
                    .toggleStyle(.switch)
                Picker("Keyboard Shortcut", selection: $preferences.globalShortcut) {
                    ForEach(GlobalShortcut.allCases, id: \.self) { Text($0.title).tag($0) }
                }.disabled(!preferences.globalShortcutEnabled)
                if let error = shortcuts.error { Text(error).font(.caption).foregroundStyle(.orange) }
                HStack {
                    Button("Hide for 30 Minutes") { preferences.pause(for: 30 * 60) }
                    if preferences.paused {
                        Button("Show Now") { preferences.paused = false }
                    }
                }.controlSize(.small)
                if #available(macOS 27.3, *) {
                    Toggle("Show time remaining in Live Activities", isOn: $preferences.showsLiveActivity)
                        .toggleStyle(.switch)
                    Text("See when effects will return or Live Weather will resume. You can also add Window Weather to Control Center.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Text("Search for “Window Weather” in Shortcuts to change, hide, or show effects.")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                Toggle("Open at login", isOn: Binding(get: { login.enabled }, set: { enabled in
                    if login.setEnabled(enabled), enabled { preferences.showSettingsOnLaunch = false }
                })).toggleStyle(.switch)
                Toggle("Show settings at launch", isOn: $preferences.showSettingsOnLaunch).toggleStyle(.switch)
                Text("When you enable Open at login, settings stay closed at launch. Reopen them from the Dock or menu bar.")
                    .font(.caption).foregroundStyle(.secondary)
                if login.needsApproval { Button("Allow in System Settings", action: login.openSettings) }
                if let error = login.error { Text(error).font(.caption).foregroundStyle(.orange) }
            }.padding(.vertical, 5)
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
    let mode: WeatherMode
    let intensity: Double
    let wind: Double
    let accumulation: Bool
    let showEffectsOnFocusedWindow: Bool
    let showSnowman: Bool
    let snowmanAppearance: SnowmanAppearance
    let movementReactionEnabled: Bool
    let paused: Bool
    let clearVersion: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PreviewWeatherView {
        let view = PreviewWeatherView(frame: NSRect(x: 0, y: 0, width: 402, height: 160))
        view.demoBackground = true
        view.simulation.setSurfaces([
            Surface(id: 1, x: 30, y: 105, width: 180, cornerRadius: WindowTracker.estimatedCornerRadius),
            Surface(id: 2, x: 233, y: 75, width: 145, cornerRadius: WindowTracker.estimatedCornerRadius),
            Surface(id: 0, x: 0, y: 159, width: 402)
        ])
        return view
    }

    func updateNSView(_ view: PreviewWeatherView, context: Context) {
        view.simulation.mode = mode
        view.simulation.intensity = intensity
        view.simulation.wind = wind
        view.simulation.accumulationEnabled = accumulation
        view.simulation.movementReactionEnabled = movementReactionEnabled
        view.snowmanAppearance = snowmanAppearance
        if view.showSnowman != showSnowman {
            view.showSnowman = showSnowman
            view.needsDisplay = true
        }
        let hiddenWindow = showEffectsOnFocusedWindow ? nil : WindowGeometry(id: 2, x: 233, y: 75, width: 145, height: 85)
        if view.hiddenFocusedWindow != hiddenWindow {
            view.hiddenFocusedWindow = hiddenWindow
            view.needsDisplay = true
        }
        if context.coordinator.clearVersion != clearVersion {
            view.simulation.clearAccumulation()
            view.needsDisplay = true
            context.coordinator.clearVersion = clearVersion
        }
        if context.coordinator.lastMode != mode {
            for _ in 0..<240 { view.simulation.update(deltaTime: 0.1) }
            context.coordinator.lastMode = mode
            view.needsDisplay = true
        }
        view.paused = paused
    }

    static func dismantleNSView(_ view: PreviewWeatherView, coordinator: Coordinator) { view.paused = true }

    final class Coordinator {
        var clearVersion = -1
        var lastMode: WeatherMode?
    }
}

final class PreviewWeatherView: WeatherView {
    var paused = true { didSet { updateAnimation() } }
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

    @objc private func windowVisibilityChanged(_ notification: Notification) {
        // Reopening can post the notification before orderFront finishes.
        DispatchQueue.main.async { [weak self] in self?.updateAnimation() }
    }

    private func updateAnimation() {
        guard !paused, let window, window.isVisible, !window.isMiniaturized,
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
