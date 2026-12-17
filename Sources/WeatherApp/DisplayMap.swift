import SwiftUI

struct DisplayMap: View {
    let screens: [NSScreen]
    @ObservedObject var preferences: Preferences
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { proxy in
            let frames = Self.layout(screens.map(\.frame), in: proxy.size)
            ForEach(Array(screens.enumerated()), id: \.element) { index, screen in
                if frames.indices.contains(index) {
                    display(screen, index: index, frame: frames[index])
                }
            }
        }
        .frame(height: 132)
    }

    private func display(_ screen: NSScreen, index: Int, frame: CGRect) -> some View {
        let key = DisplayIdentity.key(for: screen)
        let label = String(localized: "\(index + 1). \(screen.localizedName)")
        let selected = preferences.isDisplayEnabled(key)
        let outline = RoundedRectangle(cornerRadius: 7)
        return Toggle(isOn: Binding(
            get: { preferences.isDisplayEnabled(key) },
            set: { preferences.setDisplayEnabled($0, for: key) }
        )) {
            HStack(spacing: 4) {
                Text(verbatim: String(index + 1)).monospacedDigit()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            }
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: max(1, frame.width - 6), height: max(1, frame.height - 6))
            .background(selected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08), in: outline)
            .overlay {
                outline.strokeBorder(contrast == .increased ? Color.primary : selected ? .accentColor : .secondary,
                                     lineWidth: selected ? 2 : 1)
            }
            .contentShape(outline)
        }
        .toggleStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
        .position(x: frame.midX, y: frame.midY)
    }

    nonisolated static func layout(_ screens: [CGRect], in size: CGSize) -> [CGRect] {
        let bounds = screens.reduce(CGRect.null) { $0.union($1) }
        guard !bounds.isEmpty, size.width > 0, size.height > 0 else { return [] }
        let scale = min(size.width / bounds.width, size.height / bounds.height)
        // NSScreen uses a bottom-left origin. The preview in SwiftUI starts at the top left.
        return screens.map {
            CGRect(x: size.width / 2 + ($0.minX - bounds.midX) * scale,
                   y: size.height / 2 + (bounds.midY - $0.maxY) * scale,
                   width: $0.width * scale, height: $0.height * scale)
        }
    }
}
