import Foundation
import os

private let log = Logger(subsystem: "pais.Handy-Keyboard.extension", category: "AudioTranscriber")

@Observable
class AudioTranscriber {
    enum State {
        case idle, recording, transcribing
    }

    var state: State = .idle
    var transcribedText: String = ""
    var errorMessage: String?

    /// Injected by KeyboardViewController — opens a URL via the responder chain.
    var openURLHandler: ((URL) -> Void)?

    private var pollTask: Task<Void, Never>?

    // MARK: - Public

    func startRecording() {
        errorMessage = nil
        transcribedText = ""

        if DictationBridge.isSessionActive() {
            log.warning("startRecording — session active, sending start command directly")
            // Clear any stale state from previous dictation
            DictationBridge.setState(.idle)
            DictationBridge.clearCommand()
            state = .recording
            DictationBridge.sendStartCommand()
            startPolling()
        } else {
            log.warning("startRecording — no session, opening containing app")
            DictationBridge.reset()
            state = .recording

            let url = URL(string: "handykeyboard://dictation?action=start")!
            if let handler = openURLHandler {
                handler(url)
                log.warning("URL opened via handler")
            } else {
                log.error("No openURLHandler set!")
                errorMessage = "Cannot open app"
                state = .idle
                return
            }

            // Wait for session to become active, then send start command
            waitForSessionThenStart()
        }
    }

    func stopAndTranscribe() {
        log.warning("stopAndTranscribe — sending stop command")
        DictationBridge.sendStopCommand()
        state = .transcribing
        // Polling continues — will pick up the result
    }

    // MARK: - Wait for session

    private func waitForSessionThenStart() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            let startTime = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard self != nil else { return }

                // Wait up to 30s for session to become active
                if Date().timeIntervalSince(startTime) > 30 {
                    log.warning("Timed out waiting for session to start")
                    await MainActor.run {
                        self?.errorMessage = "App did not start session"
                        self?.state = .idle
                    }
                    return
                }

                if DictationBridge.isSessionActive() {
                    log.warning("Session became active, sending start command")
                    DictationBridge.sendStartCommand()
                    // Switch to normal result polling
                    await MainActor.run {
                        self?.startPolling()
                    }
                    return
                }
            }
        }
    }

    // MARK: - Polling

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            let startTime = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self else { return }

                let bridgeState = DictationBridge.currentState()
                log.warning("Poll: bridgeState=\(bridgeState.rawValue, privacy: .public)")

                switch bridgeState {
                case .done:
                    if let result = DictationBridge.currentResult() {
                        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
                        log.warning("Got result: \(trimmed.prefix(80), privacy: .public)")
                        await MainActor.run {
                            self.transcribedText = trimmed
                            self.state = .idle
                        }
                    } else {
                        log.warning("Bridge state=done but no result text")
                        await MainActor.run {
                            self.state = .idle
                        }
                    }
                    // Don't reset bridge — session stays alive
                    DictationBridge.clearCommand()
                    return

                case .error:
                    let errMsg = DictationBridge.currentError() ?? "Unknown error"
                    log.error("Bridge error: \(errMsg, privacy: .public)")
                    await MainActor.run {
                        self.errorMessage = errMsg
                        self.state = .idle
                    }
                    DictationBridge.clearCommand()
                    return

                case .recording:
                    await MainActor.run {
                        if self.state != .recording { self.state = .recording }
                    }

                case .transcribing:
                    await MainActor.run {
                        if self.state != .transcribing { self.state = .transcribing }
                    }

                case .idle:
                    break
                }

                // 60-second timeout for a single dictation
                if Date().timeIntervalSince(startTime) > 60 {
                    log.warning("Polling timed out after 60s")
                    await MainActor.run {
                        self.errorMessage = "Dictation timed out"
                        self.state = .idle
                    }
                    return
                }
            }
        }
    }
}
