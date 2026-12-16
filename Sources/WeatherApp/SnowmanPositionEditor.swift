import SwiftUI
import WeatherCore

/// A touch target inside Settings, independent of the pointer and desktop masks.
struct SnowmanPositionEditor: View {
    @ObservedObject var preferences: Preferences
    let screens: [NSScreen]
    @State private var selectedID: String?
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("눈사람 위치 조정", isExpanded: $expanded) {
            let available = screens.enumerated().filter { preferences.isDisplayEnabled(DisplayIdentity.key(for: $0.element)) }
            if let screen = available.first(where: { DisplayIdentity.key(for: $0.element) == selectedID })?.element
                ?? available.first?.element {
                VStack(spacing: 10) {
                    if available.count > 1 {
                        Picker("모니터", selection: Binding(get: { DisplayIdentity.key(for: screen) }, set: {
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
                Text("효과를 표시할 모니터를 먼저 선택해 주세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onChange(of: expanded) { _, open in if !open { cancelEditing() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if (note.object as? NSWindow)?.canBecomeMain == true { cancelEditing() }
        }
        .onDisappear(perform: cancelEditing)
        .task(id: preferences.editingSnowmanDisplayID) {
            guard preferences.editingSnowmanDisplayID != nil else { return }
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            cancelEditing()
        }
    }

    private func cancelEditing() {
        if preferences.editingSnowmanDisplayID != nil { preferences.editingSnowmanDisplayID = nil }
    }

    private func editor(for screen: NSScreen) -> some View {
        let key = SnowmanOverlay.positionKey(for: screen)
        let appearance = preferences.snowmanAppearance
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
            HStack {
                Button("가운데") { save(.init(x: 0.5, y: 0.5)) }
                Button("기본 위치") { save(reset) }
                Spacer()
                Button(editing ? "이동 취소" : "화면에서 직접 이동") {
                    preferences.editingSnowmanDisplayID = editing ? nil : key
                }
                .disabled(preferences.paused)
            }
            Text(editing
                 ? "30초 안에 화면의 눈사람을 한 번 끌어 주세요. 가려져 있으면 위 그림에서 옮겨 주세요."
                 : "위 그림을 누르거나 끌어 놓으세요. 키보드 방향키로도 옮길 수 있어요.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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

    nonisolated static func position(at point: CGPoint, in size: CGSize) -> SnowmanPosition? {
        let marker = marker(in: size)
        let rect = CGRect(x: point.x - marker.width / 2, y: size.height - point.y - marker.height / 2,
                          width: marker.width, height: marker.height)
        return SnowmanPosition.normalized(frame: rect, in: CGRect(origin: .zero, size: size))
    }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                let p = drag ?? position
                let rect = SnowmanPosition(x: p.x, y: 1 - p.y)
                    .frame(in: CGRect(origin: .zero, size: size), size: Self.marker(in: size))
                context.withCGContext { SnowmanRenderer.draw(in: $0, frame: rect, appearance: appearance) }
            }
            .background(LinearGradient(colors: [Color(red: 0.09, green: 0.17, blue: 0.29),
                                                Color(red: 0.20, green: 0.38, blue: 0.53)],
                                        startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($drag) { value, preview, _ in
                    preview = Self.position(at: value.location, in: proxy.size)
                }
                .onEnded { value in
                    if let position = Self.position(at: value.location, in: proxy.size) { save(position) }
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
        .accessibilityLabel("눈사람 위치")
        .accessibilityValue("왼쪽에서 \(Int(position.x * 100))%, 아래에서 \(Int(position.y * 100))%")
        .accessibilityAction(named: "왼쪽으로") { move(x: -0.05) }
        .accessibilityAction(named: "오른쪽으로") { move(x: 0.05) }
        .accessibilityAction(named: "위로") { move(y: 0.05) }
        .accessibilityAction(named: "아래로") { move(y: -0.05) }
    }

    private func move(x: Double = 0, y: Double = 0) {
        save(SnowmanPosition(x: position.x + x, y: position.y + y))
    }
}
