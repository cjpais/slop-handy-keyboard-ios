import AVFoundation
import MoonshineVoice
import os

private let log = Logger(subsystem: "pais.Handy-Keyboard", category: "DictationService")

@Observable
class DictationService {
    enum State {
        case idle, recording, transcribing, sessionActive
    }

    var state: State = .idle
    var statusMessage: String?

    private var audioEngine: AVAudioEngine?
    private var audioBuffer: [Float] = []
    private let bufferLock = NSLock()
    private var isCapturing = false
    private var transcriber: Transcriber?
    private var pollTask: Task<Void, Never>?
    private var interruptionObserver: Any?

    // MARK: - URL Handling

    func handleURL(_ url: URL) {
        guard url.scheme == "handykeyboard",
              url.host == "dictation" else {
            log.warning("Unknown URL: \(url, privacy: .public)")
            return
        }

        log.warning("handleURL: \(url, privacy: .public)")
        startSession()
    }

    // MARK: - Session lifecycle

    func startSession() {
        guard audioEngine == nil else {
            log.warning("startSession called but engine already running")
            return
        }

        statusMessage = nil

        AVAudioApplication.requestRecordPermission { [weak self] granted in
            guard let self else { return }
            Task { @MainActor in
                if granted {
                    self.beginSession()
                } else {
                    log.error("Microphone permission denied")
                    DictationBridge.setError("Microphone permission denied")
                    self.statusMessage = "Microphone permission denied"
                    self.state = .idle
                }
            }
        }
    }

    private func beginSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try session.setPreferredSampleRate(16000)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            log.warning("Audio session active — sampleRate=\(session.sampleRate)")
        } catch {
            log.error("Audio session error: \(error, privacy: .public)")
            DictationBridge.setError("Mic error: \(error.localizedDescription)")
            statusMessage = "Mic error: \(error.localizedDescription)"
            return
        }

        observeInterruptions()

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        log.warning("Hardware format: \(hwFormat.sampleRate)Hz, \(hwFormat.channelCount)ch")

        // Install tap at hardware format, we'll convert to 16kHz mono in the callback
        let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let converter = AVAudioConverter(from: hwFormat, to: targetFormat)

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: hwFormat) { [weak self] buffer, _ in
            guard let self, self.isCapturing else { return }

            if let converter {
                // Convert to 16kHz mono
                let frameCapacity = AVAudioFrameCount(
                    Double(buffer.frameLength) * 16000.0 / hwFormat.sampleRate
                )
                guard frameCapacity > 0,
                      let convertedBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: frameCapacity) else { return }

                var error: NSError?
                var allConsumed = false
                converter.convert(to: convertedBuffer, error: &error) { _, outStatus in
                    if allConsumed {
                        outStatus.pointee = .noDataNow
                        return nil
                    }
                    allConsumed = true
                    outStatus.pointee = .haveData
                    return buffer
                }

                if let error {
                    log.error("Audio conversion error: \(error, privacy: .public)")
                    return
                }

                guard let channelData = convertedBuffer.floatChannelData else { return }
                let samples = Array(UnsafeBufferPointer(start: channelData[0], count: Int(convertedBuffer.frameLength)))
                self.bufferLock.lock()
                self.audioBuffer.append(contentsOf: samples)
                self.bufferLock.unlock()
            } else {
                // Already 16kHz mono — just copy directly
                guard let channelData = buffer.floatChannelData else { return }
                let samples = Array(UnsafeBufferPointer(start: channelData[0], count: Int(buffer.frameLength)))
                self.bufferLock.lock()
                self.audioBuffer.append(contentsOf: samples)
                self.bufferLock.unlock()
            }
        }

        do {
            try engine.start()
            self.audioEngine = engine
            DictationBridge.setSessionActive(true)
            state = .sessionActive
            log.warning("Persistent audio session started")
        } catch {
            log.error("Engine start error: \(error, privacy: .public)")
            DictationBridge.setError("Audio engine error: \(error.localizedDescription)")
            statusMessage = "Audio engine error: \(error.localizedDescription)"
            return
        }

        // Pre-load transcriber in background
        Task.detached { [weak self] in
            do {
                _ = try self?.ensureTranscriber()
                log.warning("Transcriber pre-loaded")
            } catch {
                log.error("Failed to pre-load transcriber: \(error, privacy: .public)")
            }
        }

        startPollingForCommands()
    }

    func endSession() {
        removeInterruptionObserver()

        pollTask?.cancel()
        pollTask = nil
        isCapturing = false

        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil

        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            log.warning("Failed to deactivate audio session: \(error, privacy: .public)")
        }

        bufferLock.lock()
        audioBuffer.removeAll()
        bufferLock.unlock()

        DictationBridge.setSessionActive(false)
        DictationBridge.setState(.idle)
        DictationBridge.clearCommand()
        state = .idle
        log.warning("Session ended")
    }

    // MARK: - Audio session interruption

    private func observeInterruptions() {
        removeInterruptionObserver()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleInterruption(notification)
        }
    }

    private func removeInterruptionObserver() {
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
            interruptionObserver = nil
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        switch type {
        case .began:
            log.warning("Audio session interrupted")
            statusMessage = "Session interrupted by another app"
            DictationBridge.setError("Session interrupted")
            endSession()
        case .ended:
            log.warning("Audio session interruption ended")
        @unknown default:
            break
        }
    }

    // MARK: - Command polling

    private func startPollingForCommands() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }

                // Check session timeout
                if !DictationBridge.isSessionActive() {
                    log.warning("Session timed out")
                    await MainActor.run {
                        self.statusMessage = "Session timed out"
                        self.endSession()
                    }
                    return
                }

                guard let command = DictationBridge.currentCommand() else { continue }

                switch command {
                case .start:
                    DictationBridge.clearCommand()
                    DictationBridge.touchSession()
                    await MainActor.run {
                        self.bufferLock.lock()
                        self.audioBuffer.removeAll()
                        self.bufferLock.unlock()
                        self.isCapturing = true
                        self.state = .recording
                    }
                    DictationBridge.setState(.recording)
                    log.warning("Capturing started (background)")

                case .stop:
                    DictationBridge.clearCommand()
                    DictationBridge.touchSession()
                    await MainActor.run {
                        self.isCapturing = false
                        self.state = .transcribing
                    }
                    DictationBridge.setState(.transcribing)
                    log.warning("Capturing stopped, transcribing…")

                    // Copy buffer
                    self.bufferLock.lock()
                    let captured = self.audioBuffer
                    self.audioBuffer.removeAll()
                    self.bufferLock.unlock()

                    guard !captured.isEmpty else {
                        DictationBridge.setError("No audio captured")
                        await MainActor.run { self.state = .sessionActive }
                        continue
                    }

                    do {
                        let t = try self.ensureTranscriber()
                        let start = CFAbsoluteTimeGetCurrent()
                        let transcript = try t.transcribeWithoutStreaming(audioData: captured)
                        let dur = CFAbsoluteTimeGetCurrent() - start
                        let text = transcript.lines.map { $0.text }.joined(separator: " ")
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        let audioDur = Double(captured.count) / 16000.0

                        await MainActor.run {
                            log.warning("Audio: \(String(format: "%.1f", audioDur))s | Transcribe: \(String(format: "%.2f", dur))s")
                            if !trimmed.isEmpty {
                                DictationBridge.setResult(trimmed)
                            } else {
                                DictationBridge.setError("No speech detected")
                            }
                            self.state = .sessionActive
                        }
                    } catch {
                        await MainActor.run {
                            log.error("Transcription error: \(error, privacy: .public)")
                            DictationBridge.setError("Transcription failed: \(error.localizedDescription)")
                            self.state = .sessionActive
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func ensureTranscriber() throws -> Transcriber {
        if let transcriber { return transcriber }

        let model = ModelStorage.selectedModel
        log.warning("Loading model \(model.displayName, privacy: .public) from: \(model.modelPath, privacy: .public)")
        let loaded = try Transcriber(modelPath: model.modelPath, modelArch: model.modelArch)
        log.warning("Model loaded")
        self.transcriber = loaded
        return loaded
    }
}
