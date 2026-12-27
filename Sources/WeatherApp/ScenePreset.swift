import SwiftUI
import WeatherCore

/// Only visual settings belong to a scene. Display IDs and city data stay on the Mac.
struct WeatherScene: Codable, Equatable {
    var mode: WeatherMode
    var intensity: Double
    var wind: Double
    var windStrength: Double
    var accumulation: Bool
    var movementReactionEnabled: Bool
    var showSnowman: Bool
    var snowmanAppearance: SnowmanAppearance

    var effectiveWind: Double { wind * windStrength }
    var valid: Bool {
        (0...1).contains(intensity) && [-1.0, 0, 1].contains(wind) && (0...1).contains(windStrength)
    }
}

struct ScenePreset: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    let scene: WeatherScene
}

extension Preferences {
    var scene: WeatherScene {
        get {
            if let temporaryScene { return temporaryScene }
            let direction = adjustments.wind ?? wind
            return WeatherScene(mode: mode, intensity: adjustments.intensity ?? intensity,
                                wind: direction == 0 ? 0 : (direction < 0 ? -1 : 1),
                                windStrength: adjustments.wind == nil ? adjustments.windStrength ?? windStrength
                                    : abs(direction) * (adjustments.windStrength ?? windStrength),
                                accumulation: accumulation, movementReactionEnabled: movementReactionEnabled,
                                showSnowman: showSnowman, snowmanAppearance: snowmanAppearance)
        }
        set {
            guard newValue.valid else { return }
            if temporaryScene != nil {
                temporaryScene = newValue
                return
            }
            let old = scene
            if old.mode != newValue.mode { mode = newValue.mode }
            if old.intensity != newValue.intensity { intensity = newValue.intensity }
            if old.wind != newValue.wind { wind = newValue.wind }
            if old.windStrength != newValue.windStrength { windStrength = newValue.windStrength }
            if old.accumulation != newValue.accumulation { accumulation = newValue.accumulation }
            if old.movementReactionEnabled != newValue.movementReactionEnabled { movementReactionEnabled = newValue.movementReactionEnabled }
            if old.showSnowman != newValue.showSnowman { showSnowman = newValue.showSnowman }
            if old.snowmanAppearance != newValue.snowmanAppearance { snowmanAppearance = newValue.snowmanAppearance }
        }
    }

    func validName(_ name: String, editing: UUID?) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...48).contains(trimmed.count) && !trimmed.contains(where: \.isNewline)
            && !presets.contains { $0.id != editing && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
    }

    func saveScene(named name: String, editing: UUID? = nil) {
        guard validName(name, editing: editing) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let editing {
            guard let index = presets.firstIndex(where: { $0.id == editing }) else { return }
            presets[index].name = trimmed
        } else {
            presets.append(ScenePreset(id: UUID(), name: trimmed, scene: scene))
        }
    }
}

struct ScenePicker: View {
    @ObservedObject var preferences: Preferences
    let apply: (ScenePreset) -> Void
    @State private var name = ""
    @State private var editing: UUID?
    @State private var naming = false
    @State private var deleting: ScenePreset?

    var body: some View {
        HStack {
            Menu {
                ForEach(preferences.presets) { preset in
                    Button { apply(preset) } label: { Label(preset.name, systemImage: preset.scene.mode.symbol) }
                }
                Divider()
                Menu("Rename") {
                    ForEach(preferences.presets) { preset in
                        Button(preset.name) { editing = preset.id; name = preset.name; naming = true }
                    }
                }
                Menu("Delete") {
                    ForEach(preferences.presets) { preset in Button(preset.name) { deleting = preset } }
                }
            } label: {
                Label("Favorite scenes", systemImage: "star")
            }.disabled(preferences.presets.isEmpty)
            Spacer()
            Button("Save scene…") { editing = nil; name = ""; naming = true }
        }
        .alert(editing == nil ? String(localized: "Save scene") : String(localized: "Rename"),
               isPresented: $naming) {
            TextField("Scene name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { preferences.saveScene(named: name, editing: editing) }
                .disabled(!preferences.validName(name, editing: editing))
        } message: {
            Text("Use a unique name of up to 48 characters.")
        }
        .alert(String(localized: "Delete scene?"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { preset in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { preferences.presets.removeAll { $0.id == preset.id } }
        } message: { preset in Text(preset.name) }
    }
}
