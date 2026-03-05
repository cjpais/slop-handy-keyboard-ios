import SwiftUI

struct TranscribeView: View {
    @State private var transcriber = AudioTranscriber()

    var body: some View {
        NavigationView {
            VStack(spacing: 24) {
                // Transcription result
                ScrollView {
                    if transcriber.transcribedText.isEmpty && transcriber.state == .idle && transcriber.errorMessage == nil {
                        Text("Tap the microphone to start recording, then tap again to stop and transcribe.")
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 60)
                    } else {
                        Text(transcriber.transcribedText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)

                // Performance stats
                if let audioDur = transcriber.audioDuration, let transcribeDur = transcriber.transcriptionDuration {
                    let speedup = audioDur / transcribeDur
                    let rtf = transcribeDur / audioDur
                    VStack(spacing: 6) {
                        HStack {
                            StatLabel(title: "Audio", value: String(format: "%.1fs", audioDur))
                            StatLabel(title: "Transcribe", value: String(format: "%.2fs", transcribeDur))
                        }
                        HStack {
                            StatLabel(title: "Speed-up", value: String(format: "%.1fx", speedup))
                            StatLabel(title: "RTF", value: String(format: "%.3f", rtf))
                        }
                    }
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(8)
                }

                if let errorMessage = transcriber.errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.red)
                }

                // Record button
                Button {
                    handleTap()
                } label: {
                    ZStack {
                        Circle()
                            .fill(buttonColor)
                            .frame(width: 80, height: 80)

                        buttonContent
                    }
                }
                .disabled(transcriber.state == .transcribing)

                if transcriber.state == .transcribing {
                    Text("Transcribing...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                // Copy button
                if !transcriber.transcribedText.isEmpty && transcriber.state == .idle {
                    Button {
                        UIPasteboard.general.string = transcriber.transcribedText
                    } label: {
                        Label("Copy to Clipboard", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .navigationTitle("Transcribe")
            .task {
                transcriber.warmUp()
            }
        }
    }

    private var buttonColor: Color {
        switch transcriber.state {
        case .idle: return .accentColor
        case .recording: return .red
        case .transcribing: return .gray
        }
    }

    @ViewBuilder
    private var buttonContent: some View {
        switch transcriber.state {
        case .idle:
            Image(systemName: "mic")
                .font(.system(size: 32))
                .foregroundColor(.white)
        case .recording:
            Image(systemName: "stop.fill")
                .font(.system(size: 28))
                .foregroundColor(.white)
        case .transcribing:
            ProgressView()
                .tint(.white)
        }
    }

    private func handleTap() {
        switch transcriber.state {
        case .idle:
            transcriber.startRecording()
        case .recording:
            transcriber.stopAndTranscribe()
        case .transcribing:
            break
        }
    }
}

private struct StatLabel: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.caption)
                .fontWeight(.medium)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    TranscribeView()
}
