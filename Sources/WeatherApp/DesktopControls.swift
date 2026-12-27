import AppKit
import Carbon
import Combine
import ServiceManagement

enum GlobalShortcut: String, CaseIterable {
    case p, space, s
    var binding: ShortcutBinding { ShortcutBinding(keyCode: keyCode, modifiers: ShortcutBinding.legacyModifiers) }
    var keyCode: UInt32 {
        switch self {
        case .p: return UInt32(kVK_ANSI_P)
        case .space: return UInt32(kVK_Space)
        case .s: return UInt32(kVK_ANSI_S)
        }
    }
}

enum ShortcutAction: String, CaseIterable {
    case toggle, next, previous, clear, settings, favorite1, favorite2, favorite3
}

struct ShortcutBinding: Hashable, Codable {
    let keyCode: UInt32
    let modifiers: UInt32
    static let legacyModifiers = UInt32(controlKey | optionKey | cmdKey)
    static let flags: [(NSEvent.ModifierFlags, UInt32, String)] = [
        (.control, UInt32(controlKey), "⌃"), (.option, UInt32(optionKey), "⌥"),
        (.shift, UInt32(shiftKey), "⇧"), (.command, UInt32(cmdKey), "⌘")
    ]

    // Keep the old event IDs for the original three combinations.
    var eventID: UInt32 { modifiers == Self.legacyModifiers ? keyCode : modifiers << 8 | keyCode }

    var valid: Bool {
        let mask = Self.legacyModifiers | UInt32(shiftKey)
        guard modifiers & mask == modifiers, modifiers.nonzeroBitCount >= 2,
              modifiers & UInt32(optionKey | controlKey) != 0 else { return false }
        switch Int(keyCode) {
        case kVK_LeftArrow, kVK_UpArrow, kVK_DownArrow, kVK_RightArrow, kVK_Space: return true
        case kVK_Tab, kVK_Return: return false
        case kVK_ANSI_Q where modifiers == UInt32(controlKey | cmdKey): return false
        default: return keyCode <= kVK_ANSI_Grave
        }
    }
}

extension Preferences {
    func binding(for action: ShortcutAction) -> ShortcutBinding? {
        shortcutBindings[action.rawValue] ?? (action == .toggle ? globalShortcut.binding : nil)
    }
}

/// Registers only the selected combinations; no keyboard monitoring or Accessibility access.
final class GlobalShortcutService: ObservableObject {
    @Published private(set) var error: String?
    @Published var recording: ShortcutAction? { didSet { if recording != nil { error = nil } } }
    private var active: [ShortcutAction: (binding: ShortcutBinding, ref: EventHotKeyRef)] = [:]
    var registered: Bool { !active.isEmpty }
    private var handler: EventHandlerRef?
    var onToggle: () -> Void = {}
    var onCommand: (ShortcutAction) -> Void = { _ in }

    func apply(enabled: Bool, shortcut: GlobalShortcut, to preferences: Preferences) {
        var bindings = preferences.shortcutBindings
        if shortcut != preferences.globalShortcut { bindings[ShortcutAction.toggle.rawValue] = nil }
        commit(enabled, shortcut, bindings, to: preferences)
    }

    func assign(_ binding: ShortcutBinding?, for action: ShortcutAction, to preferences: Preferences) {
        recording = nil
        var bindings = preferences.shortcutBindings
        var shortcut = preferences.globalShortcut
        if action == .toggle, let original = GlobalShortcut.allCases.first(where: { $0.binding == (binding ?? GlobalShortcut.p.binding) }) {
            shortcut = original
            bindings[action.rawValue] = nil
        } else {
            bindings[action.rawValue] = binding
        }
        commit(preferences.globalShortcutEnabled, shortcut, bindings, to: preferences)
    }

    private func commit(_ enabled: Bool, _ shortcut: GlobalShortcut, _ bindings: [String: ShortcutBinding], to preferences: Preferences) {
        error = nil
        var requested = [ShortcutAction.toggle: shortcut.binding]
        for action in ShortcutAction.allCases {
            if let binding = bindings[action.rawValue] { requested[action] = binding }
        }
        var retained = preferences.globalShortcut
        defer {
            preferences.globalShortcut = retained
            preferences.globalShortcutEnabled = registered
        }
        guard requested.values.allSatisfy(\.valid) else {
            error = String(localized: "Use at least two modifiers including Control or Option, plus a letter, number, symbol, arrow, or Space.")
            return
        }
        guard Set(requested.values).count == requested.count else {
            error = String(localized: "Another action already uses this shortcut.")
            return
        }
        guard register(enabled ? requested : [:]) else { return }
        retained = shortcut
        preferences.shortcutBindings = bindings
    }

    private func register(_ requested: [ShortcutAction: ShortcutBinding]) -> Bool {
        if handler == nil && !requested.isEmpty {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var identifier = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                              nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
                let service = Unmanaged<GlobalShortcutService>.fromOpaque(context).takeUnretainedValue()
                guard result == noErr, identifier.signature == 0x57575448,
                      let action = service.active.first(where: { $0.value.binding.eventID == identifier.id })?.key else {
                    return OSStatus(eventNotHandledErr)
                }
                if let recording = service.recording {
                    service.recording = nil
                    if recording != action { service.error = String(localized: "Another action already uses this shortcut.") }
                } else if action == .toggle { service.onToggle() }
                else { service.onCommand(action) }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { error = String(localized: "Couldn’t set up the keyboard shortcut. (\(status))"); return false }
        }
        // Keep every working combination until Carbon accepts all replacements.
        var additions: [ShortcutAction: (binding: ShortcutBinding, ref: EventHotKeyRef)] = [:]
        for (action, binding) in requested where active[action]?.binding != binding {
            var candidate: EventHotKeyRef?
            let result = RegisterEventHotKey(binding.keyCode, binding.modifiers,
                                            EventHotKeyID(signature: 0x57575448, id: binding.eventID),
                                            GetApplicationEventTarget(), 0, &candidate)
            guard result == noErr, let candidate else {
                for item in additions.values { UnregisterEventHotKey(item.ref) }
                removeUnusedHandler()
                error = String(localized: "This shortcut is unavailable. Choose another combination. (\(result))")
                return false
            }
            additions[action] = (binding, candidate)
        }
        for (action, item) in active where item.binding != requested[action] {
            UnregisterEventHotKey(item.ref)
            active[action] = nil
        }
        active.merge(additions) { _, new in new }
        removeUnusedHandler()
        return true
    }

    private func removeUnusedHandler() {
        if !registered, let handler { RemoveEventHandler(handler); self.handler = nil }
    }

    deinit {
        for item in active.values { UnregisterEventHotKey(item.ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}

final class LoginItemService: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var needsApproval = false
    @Published private(set) var error: String?
    private let available: Bool
    private var observer: NSObjectProtocol?

    init(available: Bool = true) {
        self.available = available
        refresh()
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                         object: nil, queue: .main) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        guard available else { return }
        let status = SMAppService.mainApp.status
        needsApproval = status == .requiresApproval
        enabled = status == .enabled || needsApproval
    }

    @discardableResult func setEnabled(_ requested: Bool) -> Bool {
        guard available else { return false }
        do {
            if requested { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            error = nil
            refresh()
            return enabled == requested
        } catch {
            self.error = String(localized: "Couldn’t change the login setting. \(error.localizedDescription)")
            refresh()
            return false
        }
    }

    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
}
