import AppKit
import WeatherCore

/// A small interactive panel; the full-display weather panel stays click-through.
final class SnowmanOverlay: NSObject {
    let panel: SnowmanPanel
    let view: SnowmanView
    private let screen: NSScreen
    private let preferences: Preferences
    private let displayID: String
    private var dragOrigin: CGPoint?
    private var dragFrame: CGRect?
    private var hiddenWindow: WindowGeometry?
    private var hiddenWindows: [WindowGeometry] = []
    private var windowGeometry: [WindowGeometry] = []
    private var exclusionPaths: [CGPath] = []
    private(set) var isDragging = false
    private lazy var pan = NSPanGestureRecognizer(target: self, action: #selector(handlePan))

    // Preserve the position keys written before the display picker was introduced.
    static func positionKey(for screen: NSScreen) -> String {
        let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let serial = CGDisplaySerialNumber(number)
        return "\(CGDisplayVendorNumber(number))-\(CGDisplayModelNumber(number))-\(serial == 0 ? number : serial)"
    }

    static func defaultFrame(in bounds: CGRect, appearance: SnowmanAppearance) -> CGRect {
        let local = SnowmanRenderer.frame(in: CGRect(origin: .zero, size: bounds.size), appearance: appearance)
        return CGRect(x: bounds.minX + local.minX, y: bounds.maxY - local.maxY,
                      width: local.width, height: local.height)
    }

    init(screen: NSScreen, preferences: Preferences) {
        self.screen = screen
        self.preferences = preferences
        displayID = Self.positionKey(for: screen)
        let initial = Self.defaultFrame(in: screen.frame, appearance: preferences.snowmanAppearance)
        let frame = preferences.snowmanPosition(for: displayID)?.frame(in: screen.frame, size: initial.size) ?? initial
        panel = SnowmanPanel(contentRect: frame)
        view = SnowmanView(frame: CGRect(origin: .zero, size: frame.size))
        super.init()
        view.snowmanAppearance = preferences.snowmanAppearance
        panel.contentView = view
        pan.isEnabled = false
        pan.allowedTouchTypes = .direct
        if #available(macOS 27, *) { pan.maximumNumberOfTouches = 1 }
        view.addGestureRecognizer(pan)
        view.onDown = { [weak self] point in self?.beginDrag(at: point) }
        view.onDrag = { [weak self] point in self?.drag(to: point) }
        view.onUp = { [weak self] in self?.endDrag() }
    }

    func applySavedPosition() {
        guard !isDragging, let position = preferences.snowmanPosition(for: displayID) else { return }
        let frame = position.frame(in: screen.frame, size: panel.frame.size)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        updateMask()
        updateHitTesting()
    }

    func update(running: Bool, mode: WeatherMode, enabled: Bool, hiddenWindow: WindowGeometry?,
                appearance: SnowmanAppearance = .init(), hiddenWindows: [WindowGeometry] = [],
                windowGeometry: [WindowGeometry] = []) {
        self.hiddenWindow = hiddenWindow
        if self.hiddenWindows != hiddenWindows || self.windowGeometry != windowGeometry {
            self.hiddenWindows = hiddenWindows
            self.windowGeometry = windowGeometry
            exclusionPaths = WindowExclusionMask.paths(excluding: hiddenWindows, orderedWindows: windowGeometry)
        }
        if view.snowmanAppearance != appearance {
            cancelEditing()
            endDrag()
            let position = SnowmanPosition.normalized(frame: panel.frame, in: screen.frame)
            let size = SnowmanRenderer.frame(in: CGRect(origin: .zero, size: screen.frame.size), appearance: appearance).size
            if let position {
                panel.setFrame(position.frame(in: screen.frame, size: size), display: false)
                view.setFrameSize(size)
            }
            view.snowmanAppearance = appearance
            view.needsDisplay = true
        }
        updateMask()
        if running && mode == .snow && enabled {
            if !panel.isVisible { panel.orderFrontRegardless() }
            setDirectEditing(preferences.editingSnowmanDisplayID == displayID)
        } else {
            cancelEditing()
            endDrag()
            panel.orderOut(nil)
        }
        updateHitTesting()
    }

    func updateHitTesting() {
        if isDragging, !view.directEditing, NSEvent.pressedMouseButtons & 1 == 0 { endDrag() }
        let pointer = NSEvent.mouseLocation
        let local = CGPoint(x: pointer.x - panel.frame.minX, y: panel.frame.maxY - pointer.y)
        let ignoresMouse = !panel.isVisible || (!view.directEditing && !isDragging && !view.canGrab(at: local))
        if panel.ignoresMouseEvents != ignoresMouse { panel.ignoresMouseEvents = ignoresMouse }
    }

    // Touch has no hover. Arm only the selected, visibly outlined panel for one pan.
    // Ordinary mouse movement keeps using pixel-level click-through.
    func setDirectEditing(_ requested: Bool) {
        // Never intercept an initial touch over a covered part of another app.
        let enabled = requested && (isDragging || !view.isMasked)
        guard view.directEditing != enabled else { return }
        if !enabled, let frame = dragFrame {
            isDragging = false
            dragOrigin = nil
            dragFrame = nil
            panel.setFrame(frame, display: true)
            updateMask()
        }
        view.directEditing = enabled
        pan.isEnabled = enabled
        view.needsDisplay = true
        updateHitTesting()
    }

    private func cancelEditing() {
        if preferences.editingSnowmanDisplayID == displayID { preferences.editingSnowmanDisplayID = nil }
        setDirectEditing(false)
    }

    @objc private func handlePan(_ gesture: NSPanGestureRecognizer) {
        guard view.directEditing else { return }
        let point = panel.convertPoint(toScreen: gesture.location(in: nil))
        switch gesture.state {
        case .began:
            let translation = gesture.translation(in: nil)
            beginDrag(at: CGPoint(x: point.x - translation.x, y: point.y - translation.y))
            drag(to: point)
        case .changed: drag(to: point)
        case .ended:
            drag(to: point)
            endDrag()
            cancelEditing()
        case .cancelled, .failed: cancelEditing()
        default: break
        }
    }

    // These methods also allow deterministic tests of drag translation and saving.
    func beginDrag(at point: CGPoint) {
        dragOrigin = point
        dragFrame = panel.frame
        isDragging = true
        panel.ignoresMouseEvents = false
    }

    func drag(to point: CGPoint) {
        guard let origin = dragOrigin, let frame = dragFrame else { return }
        let proposed = frame.offsetBy(dx: point.x - origin.x, dy: point.y - origin.y)
        guard let normalized = SnowmanPosition.normalized(frame: proposed, in: screen.frame) else { return }
        panel.setFrame(normalized.frame(in: screen.frame, size: frame.size), display: true)
        updateMask()
    }

    func endDrag() {
        guard isDragging else { return }
        isDragging = false
        dragOrigin = nil
        dragFrame = nil
        if let position = SnowmanPosition.normalized(frame: panel.frame, in: screen.frame) {
            preferences.setSnowmanPosition(position, for: displayID)
        }
        updateHitTesting()
    }

    private func updateMask() {
        func localRect(_ hidden: WindowGeometry) -> CGRect {
            let globalTop = screen.frame.maxY - hidden.y
            return CGRect(x: screen.frame.minX + hidden.x - panel.frame.minX,
                          y: panel.frame.maxY - globalTop, width: hidden.width, height: hidden.height)
        }
        let mask = hiddenWindow.map(localRect)
        var translation = CGAffineTransform(translationX: screen.frame.minX - panel.frame.minX,
                                             y: panel.frame.maxY - screen.frame.maxY)
        let paths = exclusionPaths.compactMap { $0.copy(using: &translation) }
        if view.hiddenRect != mask || view.hiddenPaths != paths {
            view.hiddenRect = mask
            view.hiddenPaths = paths
            view.needsDisplay = true
        }
    }

    func close() {
        cancelEditing()
        endDrag()
        panel.close()
    }
}

final class SnowmanPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(contentRect: CGRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
    }
}

final class SnowmanView: NSView {
    var directEditing = false
    var hiddenRect: CGRect?
    var hiddenRects: [CGRect] = []
    var hiddenPaths: [CGPath] = []
    var snowmanAppearance = SnowmanAppearance()
    var onDown: ((CGPoint) -> Void)?
    var onDrag: ((CGPoint) -> Void)?
    var onUp: (() -> Void)?
    var isMasked: Bool {
        hiddenRect?.intersects(bounds) == true || hiddenRects.contains { $0.intersects(bounds) }
            || hiddenPaths.contains { $0.boundingBoxOfPath.intersects(bounds) }
    }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }
    override var needsPanelToBecomeKey: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func canGrab(at point: CGPoint) -> Bool {
        !(hiddenRect?.contains(point) ?? false) && !hiddenRects.contains(where: { $0.contains(point) })
            && !hiddenPaths.contains(where: { $0.contains(point) })
            && SnowmanRenderer.contains(point, in: bounds)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        context.saveGState()
        defer { context.restoreGState() }
        for rect in hiddenRects + (hiddenRect.map { [$0] } ?? []) {
            let cover = rect.intersection(bounds)
            guard !cover.isNull, !cover.isEmpty else { continue }
            context.addRect(bounds)
            context.addRect(cover)
            context.clip(using: .evenOdd)
        }
        for path in hiddenPaths {
            context.addRect(bounds)
            context.addPath(path)
            context.clip(using: .evenOdd)
        }
        SnowmanRenderer.draw(in: context, frame: bounds, appearance: snowmanAppearance)
        if directEditing {
            context.setStrokeColor(NSColor.systemCyan.cgColor)
            context.setLineWidth(2)
            context.addPath(CGPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), cornerWidth: 10,
                                   cornerHeight: 10, transform: nil))
            context.strokePath()
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        guard !directEditing, canGrab(at: convert(event.locationInWindow, from: nil)), let window else { return }
        onDown?(window.convertPoint(toScreen: event.locationInWindow))
    }

    override func mouseDragged(with event: NSEvent) {
        guard !directEditing, let window else { return }
        onDrag?(window.convertPoint(toScreen: event.locationInWindow))
    }

    override func mouseUp(with event: NSEvent) { if !directEditing { onUp?() } }
}
