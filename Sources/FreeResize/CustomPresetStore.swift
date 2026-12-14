import Foundation

struct SizePreset: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var width: Double
    var height: Double

    init(id: UUID = UUID(), name: String, width: Double, height: Double) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
    }
}

@MainActor
final class CustomPresetStore: ObservableObject {
    private enum Keys {
        static let presets = "FreeResize.sizePresets"
        static let hotKeysEnabled = "FreeResize.hotKeysEnabled"
    }

    @Published var presets: [SizePreset] {
        didSet { savePresets() }
    }

    @Published var hotKeysEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hotKeysEnabled, forKey: Keys.hotKeysEnabled)
        }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Keys.presets),
           let decoded = try? JSONDecoder().decode([SizePreset].self, from: data) {
            self.presets = decoded
        } else {
            self.presets = [
                SizePreset(name: "Finder コンパクト", width: 760, height: 520),
                SizePreset(name: "標準ワークスペース", width: 1080, height: 740),
                SizePreset(name: "縦長メモ・設定向け", width: 640, height: 820)
            ]
        }

        if UserDefaults.standard.object(forKey: Keys.hotKeysEnabled) != nil {
            self.hotKeysEnabled = UserDefaults.standard.bool(forKey: Keys.hotKeysEnabled)
        } else {
            self.hotKeysEnabled = true
        }
    }

    func addPreset(name: String, width: Double, height: Double) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "\(Int(width)) × \(Int(height))" : trimmed
        presets.append(SizePreset(name: finalName, width: width, height: height))
    }

    func deletePreset(_ preset: SizePreset) {
        presets.removeAll { $0.id == preset.id }
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: Keys.presets)
        }
    }
}
