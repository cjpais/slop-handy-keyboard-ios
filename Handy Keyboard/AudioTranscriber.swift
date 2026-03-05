import AVFoundation
import MoonshineVoice
import os

private let log = Logger(subsystem: "pais.Handy-Keyboard", category: "AudioTranscriber")

@Observable
class AudioTranscriber {
    enum State {
        case idle, recording, transcribing
    }

    var state: State = .idle
    var transcribedText: String = ""
    var errorMessage: String?
    var audioDuration: Double?
    var transcriptionDuration: Double?

    private var recorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var transcriber: Transcriber?

    private static let tempDir: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("recordings")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    // MARK: - Public

    func startRecording() {
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            guard let self else { return }
            Task { @MainActor in
                if granted {
                    self.beginRecording()
                } else {
                    log.error("Microphone permission denied")
                    self.errorMessage = "Microphone permission denied — enable it in Settings."
                }
            }
        }
    }

    func stopAndTranscribe() {
        guard let recorder, recorder.isRecording else {
            log.warning("stopAndTranscribe called but recorder not active")
            state = .idle
            return
        }

        recorder.stop()
        self.recorder = nil

        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            log.warning("Failed to deactivate audio session: \(error, privacy: .public)")
        }

        guard let url = recordingURL else {
            errorMessage = "No recording file"
            state = .idle
            return
        }

        let captured: [Float]
        do {
            captured = try readSamplesFromFile(url)
            log.info("Read \(captured.count) samples from file")
        } catch {
            log.error("Failed to read recording: \(error, privacy: .public)")
            errorMessage = "Failed to read recording"
            state = .idle
            return
        }

        try? FileManager.default.removeItem(at: url)
        recordingURL = nil

        guard !captured.isEmpty else {
            state = .idle
            return
        }

        let audioDur = Double(captured.count) / 16000.0
        state = .transcribing

        Task.detached { [weak self] in
            guard let self else { return }
            do {
                let t = try self.ensureTranscriber()
                let start = CFAbsoluteTimeGetCurrent()
                let transcript = try t.transcribeWithoutStreaming(audioData: captured)
                let dur = CFAbsoluteTimeGetCurrent() - start
                let text = transcript.lines.map { $0.text }.joined(separator: " ")
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

                log.info("Audio: \(String(format: "%.1f", audioDur))s | Transcribe: \(String(format: "%.2f", dur))s | RTF: \(String(format: "%.3f", dur / audioDur))")

                await MainActor.run {
                    self.audioDuration = audioDur
                    self.transcriptionDuration = dur
                    if !trimmed.isEmpty {
                        self.transcribedText = trimmed
                    }
                    self.state = .idle
                }
            } catch {
                log.error("Transcription error: \(error, privacy: .public)")
                await MainActor.run {
                    self.errorMessage = "Transcription failed: \(error.localizedDescription)"
                    self.state = .idle
                }
            }
        }
    }

    func warmUp() {
        Task.detached { [weak self] in
            guard let self else { return }
            do {
                let t = try self.ensureTranscriber()
                let blank = [Float](repeating: 0, count: 16000)
                let start = CFAbsoluteTimeGetCurrent()
                _ = try t.transcribeWithoutStreaming(audioData: blank)
                log.info("Warm-up took \(String(format: "%.2f", CFAbsoluteTimeGetCurrent() - start))s")
            } catch {
                log.error("Warm-up failed: \(error, privacy: .public)")
            }
        }
    }

    // MARK: - Private

    private func beginRecording() {
        errorMessage = nil
        audioDuration = nil
        transcriptionDuration = nil

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setPreferredSampleRate(16000)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            log.info("Audio session active — sampleRate=\(session.sampleRate) inputAvailable=\(session.isInputAvailable)")
        } catch {
            log.error("Audio session error: \(error, privacy: .public)")
            errorMessage = "Could not activate microphone: \(error.localizedDescription)"
            return
        }

        let url = Self.tempDir.appendingPathComponent("rec_\(ProcessInfo.processInfo.systemUptime).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]

        do {
            let rec = try AVAudioRecorder(url: url, settings: settings)
            rec.prepareToRecord()
            if rec.record() {
                self.recorder = rec
                self.recordingURL = url
                state = .recording
                log.info("Recording started")
            } else {
                log.error("record() returned false — category=\(session.category.rawValue, privacy: .public) sampleRate=\(session.sampleRate)")
                errorMessage = "Could not start recording"
            }
        } catch {
            log.error("AVAudioRecorder init error: \(error, privacy: .public)")
            errorMessage = "Record error: \(error.localizedDescription)"
        }
    }

    private func readSamplesFromFile(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let frameCount = AVAudioFrameCount(file.length)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw NSError(domain: "AudioTranscriber", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not create buffer"])
        }
        try file.read(into: buffer)
        guard let channelData = buffer.floatChannelData else {
            throw NSError(domain: "AudioTranscriber", code: 2, userInfo: [NSLocalizedDescriptionKey: "No channel data"])
        }
        return Array(UnsafeBufferPointer(start: channelData[0], count: Int(buffer.frameLength)))
    }

    private func ensureTranscriber() throws -> Transcriber {
        if let transcriber { return transcriber }

        let model = ModelStorage.selectedModel
        log.info("Loading model \(model.displayName, privacy: .public) from: \(model.modelPath, privacy: .public)")
        let loaded = try Transcriber(modelPath: model.modelPath, modelArch: model.modelArch)
        log.info("Model loaded")
        self.transcriber = loaded
        return loaded
    }
}
