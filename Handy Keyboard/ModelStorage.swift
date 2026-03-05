import Foundation
import MoonshineVoice

enum MoonshineModel: String, CaseIterable, Identifiable {
    case tinyStreaming = "tiny-streaming-en"
    case smallStreaming = "small-streaming-en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tinyStreaming: "Tiny Streaming"
        case .smallStreaming: "Small Streaming"
        }
    }

    var modelArch: ModelArch {
        switch self {
        case .tinyStreaming: .tinyStreaming
        case .smallStreaming: .smallStreaming
        }
    }

    var modelPath: String {
        Bundle.main.resourceURL!
            .appendingPathComponent("Models")
            .appendingPathComponent(rawValue)
            .path
    }
}

enum ModelStorage {
    static let appGroupID = "group.pais.Handy-Keyboard"

    private static let selectedModelKey = "selectedModel"

    static var selectedModel: MoonshineModel {
        get {
            if let raw = UserDefaults.standard.string(forKey: selectedModelKey),
               let model = MoonshineModel(rawValue: raw) {
                return model
            }
            return .smallStreaming
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: selectedModelKey)
        }
    }
}
