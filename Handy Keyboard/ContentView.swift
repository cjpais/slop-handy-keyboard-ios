import SwiftUI

struct ContentView: View {
    var dictationService: DictationService

    var body: some View {
        TabView {
            SetupView(dictationService: dictationService)
                .tabItem {
                    Label("Setup", systemImage: "keyboard")
                }

            TranscribeView()
                .tabItem {
                    Label("Transcribe", systemImage: "mic")
                }
        }
    }
}

struct SetupView: View {
    var dictationService: DictationService
    @State private var testText = ""
    @State private var selectedModel = ModelStorage.selectedModel

    private var isSessionActive: Bool {
        switch dictationService.state {
        case .sessionActive, .recording, .transcribing:
            return true
        case .idle:
            return false
        }
    }

    private var serviceToggleBinding: Binding<Bool> {
        Binding(
            get: { isSessionActive },
            set: { newValue in
                if newValue {
                    dictationService.startSession()
                } else {
                    dictationService.endSession()
                }
            }
        )
    }

    private var statusDescription: String {
        switch dictationService.state {
        case .recording:
            return "Recording..."
        case .transcribing:
            return "Transcribing..."
        case .sessionActive:
            return "Ready — listening for keyboard input"
        case .idle:
            return "Stopped"
        }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {

                    // Dictation Service Toggle
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: serviceToggleBinding) {
                            HStack(spacing: 12) {
                                Image(systemName: isSessionActive ? "mic.circle.fill" : "mic.circle")
                                    .font(.system(size: 32))
                                    .foregroundColor(isSessionActive ? .green : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Dictation Service")
                                        .font(.headline)
                                    Text(statusDescription)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }

                        if let message = dictationService.statusMessage {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                                    .font(.caption)
                                Text(message)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                    // Model Selection
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Voice Model")
                            .font(.title2)
                            .fontWeight(.semibold)

                        Picker("Model", selection: $selectedModel) {
                            ForEach(MoonshineModel.allCases) { model in
                                Text(model.displayName).tag(model)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                    // Setup Instructions
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Setup Instructions")
                            .font(.title2)
                            .fontWeight(.semibold)

                        SetupStepView(
                            number: 1,
                            title: "Open Settings",
                            description: "Go to Settings > General > Keyboard > Keyboards"
                        )

                        SetupStepView(
                            number: 2,
                            title: "Add New Keyboard",
                            description: "Tap \"Add New Keyboard...\" and select \"Handy Keyboard\""
                        )

                        SetupStepView(
                            number: 3,
                            title: "Allow Full Access",
                            description: "Tap on Handy Keyboard and enable \"Allow Full Access\" for voice transcription features"
                        )

                        SetupStepView(
                            number: 4,
                            title: "Switch Keyboards",
                            description: "When typing, tap the globe icon to switch to Handy Keyboard"
                        )
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                    // Test Area
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Test Your Keyboard")
                            .font(.title2)
                            .fontWeight(.semibold)

                        Text("Tap below and switch to Handy Keyboard to test it out:")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        TextField("Type here to test...", text: $testText, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(5...10)
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                    Spacer()
                }
                .padding()
            }
            .navigationTitle("Handy Keyboard")
            .onChange(of: selectedModel) {
                ModelStorage.selectedModel = selectedModel
            }
        }
    }
}

struct SetupStepView: View {
    let number: Int
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundColor(.white)
                .frame(width: 28, height: 28)
                .background(Color.accentColor)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
    }
}

#Preview {
    ContentView(dictationService: DictationService())
}
