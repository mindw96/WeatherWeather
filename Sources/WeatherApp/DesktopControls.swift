import AppKit
import Carbon
import Combine
import ServiceManagement

enum GlobalShortcut: String, CaseIterable {
    case p, space, s
    var title: String { "⌃⌥⌘" + (self == .space ? "Space" : rawValue.uppercased()) }
    var keyCode: UInt32 {
        switch self {
        case .p: return UInt32(kVK_ANSI_P)
        case .space: return UInt32(kVK_Space)
        case .s: return UInt32(kVK_ANSI_S)
        }
    }
}

/// Registers only the selected combination; no keyboard monitoring or Accessibility access.
final class GlobalShortcutService: ObservableObject {
    @Published private(set) var error: String?
    private var activeShortcut: GlobalShortcut?
    var registered: Bool { activeShortcut != nil }
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onToggle: () -> Void = {}

    func apply(enabled: Bool, shortcut: GlobalShortcut, to preferences: Preferences) {
        error = nil
        if enabled {
            if activeShortcut != shortcut { register(shortcut) }
        } else {
            if let hotKey { UnregisterEventHotKey(hotKey) }
            if let handler { RemoveEventHandler(handler) }
            hotKey = nil
            handler = nil
            activeShortcut = nil
        }
        preferences.globalShortcut = activeShortcut ?? shortcut
        preferences.globalShortcutEnabled = registered
    }

    private func register(_ shortcut: GlobalShortcut) {
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var identifier = EventHotKeyID()
                let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                              nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
                let service = Unmanaged<GlobalShortcutService>.fromOpaque(context).takeUnretainedValue()
                guard result == noErr, identifier.signature == 0x57575448, identifier.id == service.activeShortcut?.keyCode else {
                    return OSStatus(eventNotHandledErr)
                }
                service.onToggle()
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { error = String(localized: "Couldn’t set up the keyboard shortcut. (\(status))"); return }
        }
        // Keep the working combination until Carbon accepts its replacement.
        var candidate: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.keyCode, UInt32(controlKey | optionKey | cmdKey),
                                        EventHotKeyID(signature: 0x57575448, id: shortcut.keyCode),
                                        GetApplicationEventTarget(), 0, &candidate)
        guard result == noErr, let candidate else {
            if hotKey == nil, let handler {
                RemoveEventHandler(handler)
                self.handler = nil
            }
            error = String(localized: "This shortcut is unavailable. Choose another combination. (\(result))")
            return
        }
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = candidate
        activeShortcut = shortcut
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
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
