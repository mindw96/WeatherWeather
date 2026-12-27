import SwiftUI
import WeatherCore

/// A touch target inside Settings, independent of the pointer and desktop masks.
struct SnowmanPositionEditor: View {
    @ObservedObject var preferences: Preferences
    let screens: [NSScreen]
    @State private var selectedID: String?
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("Position Snowman", isExpanded: $expanded) {
            let available = screens.enumerated().filter { preferences.allowsSnowman(on: DisplayIdentity.key(for: $0.element)) }
            if let screen = available.first(where: { DisplayIdentity.key(for: $0.element) == selectedID })?.element
                ?? available.first?.element {
                VStack(spacing: 10) {
                    if available.count > 1 {
                        Picker("Display", selection: Binding(get: { DisplayIdentity.key(for: screen) }, set: {
                            cancelEditing()
                            selectedID = $0
                        })) {
                            ForEach(available, id: \.element) { index, display in
                                Text("\(index + 1). \(display.localizedName)").tag(DisplayIdentity.key(for: display))
                            }
                        }
                    }
                    editor(for: screen)
                        .id(DisplayIdentity.key(for: screen))
                }
                .padding(.top, 8)
            } else {
                Text("Select a display for effects first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onChange(of: expanded) { _, open in if !open { cancelEditing() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if (note.object as? NSWindow)?.canBecomeMain == true { cancelEditing() }
        }
        .onDisappear(perform: cancelEditing)
    }

    private func cancelEditing() {
        if preferences.editingSnowmanDisplayID != nil { preferences.editingSnowmanDisplayID = nil }
    }

    private func editor(for screen: NSScreen) -> some View {
        let key = SnowmanOverlay.positionKey(for: screen)
        let appearance = preferences.scene.snowmanAppearance
        let initial = SnowmanOverlay.defaultFrame(in: screen.frame, appearance: appearance)
        let reset = SnowmanPosition.normalized(frame: initial, in: screen.frame) ?? SnowmanPosition(x: 1, y: 0)
        let position = preferences.snowmanPosition(for: key) ?? reset
        let editing = preferences.editingSnowmanDisplayID == key
        let save: (SnowmanPosition) -> Void = { value in
            cancelEditing()
            preferences.setSnowmanPosition(value, for: key)
        }
        return VStack(spacing: 8) {
            SnowmanMap(position: position, appearance: appearance, save: save)
                .aspectRatio(screen.frame.width / screen.frame.height, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 152)
            ViewThatFits(in: .horizontal) {
                HStack { positionActions(save, editing: editing, key: key, reset: reset) }
                VStack { positionActions(save, editing: editing, key: key, reset: reset) }
            }
            Text(editing
                 ? String(localized: "Drag the snowman on your desktop within 30 seconds. If it’s hidden, move it in the preview above.")
                 : String(localized: "Click or drag in the preview above. You can also use the arrow keys."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func positionActions(_ save: @escaping (SnowmanPosition) -> Void, editing: Bool,
                                 key: String, reset: SnowmanPosition) -> some View {
        Button("Center") { save(.init(x: 0.5, y: 0.5)) }
        Button("Reset Position") { save(reset) }
        if editing {
            Button("Cancel Move", action: cancelEditing).keyboardShortcut(.cancelAction)
        } else {
            Button("Move on Desktop") { preferences.editingSnowmanDisplayID = key }
                .disabled(preferences.paused || preferences.activeBatteryBehavior == .pause)
        }
    }
}

/// AppKit stores a bottom-up coordinate. SwiftUI's canvas and gestures start at the top.
struct SnowmanMap: View {
    let position: SnowmanPosition
    let appearance: SnowmanAppearance
    let save: (SnowmanPosition) -> Void
    @GestureState private var drag: SnowmanPosition?

    nonisolated private static func marker(in size: CGSize) -> CGSize {
        let height = min(38, size.height * 0.45, size.width * 0.45)
        return CGSize(width: height * 100 / 116, height: height)
    }

    nonisolated private static func frame(for position: SnowmanPosition, in size: CGSize) -> CGRect {
        SnowmanPosition(x: position.x, y: 1 - position.y)
            .frame(in: CGRect(origin: .zero, size: size), size: marker(in: size))
    }

    nonisolated static func position(at point: CGPoint, in size: CGSize,
                                     grab: (start: CGPoint, position: SnowmanPosition)? = nil) -> SnowmanPosition? {
        var center = point
        if let grab {
            let frame = frame(for: grab.position, in: size)
            if frame.contains(grab.start) {
                center.x += frame.midX - grab.start.x
                center.y += frame.midY - grab.start.y
            }
        }
        let marker = marker(in: size)
        let rect = CGRect(x: center.x - marker.width / 2, y: size.height - center.y - marker.height / 2,
                          width: marker.width, height: marker.height)
        return SnowmanPosition.normalized(frame: rect, in: CGRect(origin: .zero, size: size))
    }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                let rect = Self.frame(for: drag ?? position, in: size)
                context.withCGContext { SnowmanRenderer.draw(in: $0, frame: rect, appearance: appearance) }
            }
            .background(LinearGradient(colors: [Color(red: 0.09, green: 0.17, blue: 0.29),
                                                Color(red: 0.20, green: 0.38, blue: 0.53)],
                                        startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($drag) { value, preview, _ in
                    preview = Self.position(at: value.location, in: proxy.size, grab: (value.startLocation, position))
                }
                .onEnded { value in
                    if let result = Self.position(at: value.location, in: proxy.size, grab: (value.startLocation, position)),
                       result != position { save(result) }
                })
        }
        .focusable()
        .onMoveCommand { direction in
            switch direction {
            case .left: move(x: -0.05)
            case .right: move(x: 0.05)
            case .up: move(y: 0.05)
            case .down: move(y: -0.05)
            default: break
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Snowman position")
        .accessibilityValue(String(localized: "\(Int((position.x * 100).rounded()))% from the left, \(Int((position.y * 100).rounded()))% from the bottom"))
        .accessibilityAction(named: "Move left") { move(x: -0.05) }
        .accessibilityAction(named: "Move right") { move(x: 0.05) }
        .accessibilityAction(named: "Move up") { move(y: 0.05) }
        .accessibilityAction(named: "Move down") { move(y: -0.05) }
    }

    private func move(x: Double = 0, y: Double = 0) {
        save(SnowmanPosition(x: position.x + x, y: position.y + y))
    }
}
