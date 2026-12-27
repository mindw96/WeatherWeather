import Carbon
import SwiftUI

private extension ShortcutAction {
    var title: String {
        switch self {
        case .toggle: String(localized: "Hide or Show Effects")
        case .next: String(localized: "Next Effect")
        case .previous: String(localized: "Previous Effect")
        case .clear: String(localized: "Clear Accumulation")
        case .settings: String(localized: "Open Settings…")
        case .favorite1: String(localized: "Favorite 1")
        case .favorite2: String(localized: "Favorite 2")
        case .favorite3: String(localized: "Favorite 3")
        }
    }
}

private extension ShortcutBinding {
    var title: String {
        Self.flags.filter { modifiers & $0.1 != 0 }.map(\.2).joined() + keyName
    }

    var keyName: String {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default: break
        }
        // Read the active Latin layout so physical key codes also display correctly on AZERTY.
        guard valid, let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData),
              let bytes = CFDataGetBytePtr(Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()) else { return "#\(keyCode)" }
        defer { withExtendedLifetime(source) {} }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        var state: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let result = UCKeyTranslate(layout, UInt16(clamping: keyCode), UInt16(kUCKeyActionDisplay), 0,
                                    UInt32(LMGetKbdType()), UInt32(kUCKeyTranslateNoDeadKeysMask),
                                    &state, chars.count, &length, &chars)
        return result == noErr && length > 0 ? String(utf16CodeUnits: chars, count: length).uppercased() : "#\(keyCode)"
    }

    init(event: NSEvent) {
        let flags = Self.flags.filter { event.modifierFlags.contains($0.0) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: flags.reduce(0) { $0 | $1.1 })
    }
}

struct ShortcutSettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var shortcuts: GlobalShortcutService
    @State private var editing = false

    var body: some View {
        HStack {
            Toggle(isOn: Binding(
                get: { preferences.globalShortcutEnabled },
                set: { shortcuts.apply(enabled: $0, shortcut: preferences.globalShortcut, to: preferences) }
            )) {
                Text("Global Shortcuts").frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Customize…") { editing = true }
                .sheet(isPresented: $editing, onDismiss: { shortcuts.recording = nil }) { editor }
        }
        if let error = shortcuts.error { Text(error).font(.caption).foregroundStyle(.orange) }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Global Shortcuts").font(.headline)
            Text("Use at least two modifiers including Control or Option, plus a letter, number, symbol, arrow, or Space.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(ShortcutAction.allCases, id: \.self) { action in
                let current = preferences.binding(for: action)
                let listening = shortcuts.recording == action
                let key = listening ? String(localized: "Press keys…") : current?.title
                HStack {
                    Text(action.title)
                    Spacer()
                    Button {
                        shortcuts.recording = listening ? nil : action
                    } label: {
                        Text(key ?? String(localized: "Record…"))
                            .frame(minWidth: 114)
                    }
                    .accessibilityLabel(action.title)
                    .accessibilityValue(key ?? String(localized: "None"))
                    Button {
                        shortcuts.assign(nil, for: action, to: preferences)
                    } label: {
                        Image(systemName: action == .toggle ? "arrow.counterclockwise" : "minus.circle")
                    }.buttonStyle(.borderless)
                    .accessibilityLabel(action == .toggle ? String(localized: "Reset to ⌃⌥⌘P") : String(localized: "Remove shortcut for \(action.title)"))
                    .disabled(action == .toggle ? current == GlobalShortcut.p.binding : current == nil)
                }
            }
            if let error = shortcuts.error { Text(error).font(.callout).foregroundStyle(.orange) }
            HStack {
                if shortcuts.recording != nil { Text("Press Esc to cancel.").foregroundStyle(.secondary) }
                Spacer()
                Button("Done") { editing = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 390)
        .background {
            if let action = shortcuts.recording {
                KeyCapture { event in
                    if event.keyCode == kVK_Escape { shortcuts.recording = nil }
                    else { shortcuts.assign(ShortcutBinding(event: event), for: action, to: preferences) }
                }.id(action)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            shortcuts.recording = nil
        }
    }
}

// Only the focused sheet receives keys. No event taps or global monitors.
private struct KeyCapture: NSViewRepresentable {
    let receive: (NSEvent) -> Void

    func makeNSView(context: Context) -> CaptureView { CaptureView() }
    func updateNSView(_ view: CaptureView, context: Context) { view.receive = receive }

    final class CaptureView: NSView {
        var receive: ((NSEvent) -> Void)?
        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self else { return false }
            keyDown(with: event)
            return true
        }

        override func keyDown(with event: NSEvent) {
            if !event.isARepeat { receive?(event) }
        }
    }
}

extension GlobalShortcutService {
    @MainActor static func validateBindings(checks: inout [String: Bool]) {
        let suite = "org.windowweather.shortcuts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("space", forKey: "globalShortcut")
        let prefs = Preferences(defaults: defaults)
        let service = GlobalShortcutService()
        let custom = ShortcutBinding(keyCode: UInt32(kVK_ANSI_N), modifiers: ShortcutBinding.legacyModifiers | UInt32(shiftKey))
        let other = ShortcutBinding(keyCode: custom.keyCode, modifiers: ShortcutBinding.legacyModifiers)
        let invalid = ShortcutBinding(keyCode: custom.keyCode, modifiers: UInt32(cmdKey))
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift, .command, .option, .control, .capsLock],
                                     timestamp: 0, windowNumber: 0, context: nil, characters: "N", charactersIgnoringModifiers: "n",
                                     isARepeat: false, keyCode: UInt16(custom.keyCode))
        checks["shortcutCapturesOnlySupportedModifiers"] = event.map { ShortcutBinding(event: $0) } == custom
            && !custom.keyName.isEmpty && GlobalShortcut.space.binding.title == "⌃⌥⌘Space"
        checks["shortcutMigrationKeepsToggleOnly"] = prefs.binding(for: .toggle) == GlobalShortcut.space.binding
            && ShortcutAction.allCases.dropFirst().allSatisfy { prefs.binding(for: $0) == nil }
        service.assign(invalid, for: .next, to: prefs)
        checks["shortcutRejectsUnsafeBindings"] = service.error != nil && prefs.binding(for: .next) == nil
            && !ShortcutBinding(keyCode: UInt32.max, modifiers: custom.modifiers).valid
        service.assign(custom, for: .toggle, to: prefs)
        service.assign(other, for: .next, to: prefs)
        let restored = Preferences(defaults: defaults)
        checks["shortcutEditingRemainsOptIn"] = !service.registered && !restored.globalShortcutEnabled
            && restored.binding(for: .next) == other && restored.binding(for: .toggle) == custom
        var received: [ShortcutAction] = []
        service.onToggle = { received.append(.toggle) }
        service.onCommand = { received.append($0) }
        service.apply(enabled: true, shortcut: restored.globalShortcut, to: restored)
        service.assign(custom, for: .next, to: restored)
        checks["shortcutDuplicateKeepsBindings"] = service.error != nil && service.registered
            && restored.binding(for: .next) == other && Preferences(defaults: defaults).binding(for: .next) == other
        func press(_ binding: ShortcutBinding) {
            var event: EventRef?
            guard CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                              GetCurrentEventTime(), 0, &event) == noErr, let event else { return }
            defer { ReleaseEvent(event) }
            var id = EventHotKeyID(signature: 0x57575448, id: binding.eventID)
            SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              MemoryLayout<EventHotKeyID>.size, &id)
            SendEventToEventTarget(event, GetApplicationEventTarget())
        }
        press(custom)
        press(other)
        checks["shortcutModifiersSelectCorrectAction"] = received == [.toggle, .next]
        service.recording = .favorite1
        press(other)
        checks["shortcutRecordingDoesNotTriggerActions"] = service.error != nil && service.recording == nil && received.count == 2
        service.assign(nil, for: .next, to: restored)
        service.assign(other, for: .favorite3, to: restored)
        press(other)
        checks["shortcutReassignedToFavorite"] = received == [.toggle, .next, .favorite3] && restored.binding(for: .next) == nil
        service.apply(enabled: false, shortcut: restored.globalShortcut, to: restored)
        press(custom)
        press(other)
        checks["shortcutDisableRetainsAssignedKeys"] = !service.registered && received.count == 3
            && Preferences(defaults: defaults).binding(for: .favorite3) == other
    }
}
