import UIKit
import os

private let log = Logger(subsystem: "pais.Handy-Keyboard.extension", category: "KeyboardVC")

class KeyboardViewController: UIInputViewController {

    private var keyboardView: UIStackView!
    private var isShiftEnabled = false

    // MARK: - Voice transcription

    private let transcriber = AudioTranscriber()
    private var micButton: UIButton?
    private var shiftButton: UIButton?
    private var spaceButton: UIButton?
    private var letterButtons: [UIButton] = []
    private var stateObservation: Task<Void, Never>?

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupKeyboard()
        wireTranscriber()
        observeTranscriberState()
    }

    deinit {
        stateObservation?.cancel()
    }

    // MARK: - URL opening via responder chain

    private func wireTranscriber() {
        transcriber.openURLHandler = { [weak self] url in
            self?.openAppURL(url)
        }
    }

    private func openAppURL(_ url: URL) {
        log.warning("openAppURL: \(url.absoluteString, privacy: .public)")
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r.responds(to: selector) {
                r.perform(selector, with: url, with: nil)
                return
            }
            responder = r.next
        }
        log.error("No responder found for openURL:")
    }

    // MARK: - Keyboard layout

    private func setupKeyboard() {
        view.backgroundColor = .secondarySystemBackground

        keyboardView = UIStackView()
        keyboardView.axis = .vertical
        keyboardView.distribution = .fillEqually
        keyboardView.spacing = 11
        keyboardView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(keyboardView)

        NSLayoutConstraint.activate([
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 3),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -3),
            keyboardView.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4)
        ])

        keyboardView.addArrangedSubview(
            makeLetterRow(["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"])
        )
        keyboardView.addArrangedSubview(
            makeCenteredLetterRow(["a", "s", "d", "f", "g", "h", "j", "k", "l"])
        )
        keyboardView.addArrangedSubview(makeShiftRow())
        keyboardView.addArrangedSubview(makeBottomRow())
    }

    private func makeLetterRow(_ keys: [String]) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 6
        for key in keys {
            row.addArrangedSubview(makeKey(key, style: .letter))
        }
        return row
    }

    private func makeCenteredLetterRow(_ keys: [String]) -> UIStackView {
        let container = UIStackView()
        container.axis = .horizontal
        container.spacing = 0

        let left = UIView()
        let right = UIView()
        left.translatesAutoresizingMaskIntoConstraints = false
        right.translatesAutoresizingMaskIntoConstraints = false

        let letters = UIStackView()
        letters.axis = .horizontal
        letters.distribution = .fillEqually
        letters.spacing = 6
        for key in keys {
            letters.addArrangedSubview(makeKey(key, style: .letter))
        }

        container.addArrangedSubview(left)
        container.addArrangedSubview(letters)
        container.addArrangedSubview(right)

        left.widthAnchor.constraint(equalTo: container.widthAnchor, multiplier: 0.05).isActive = true
        right.widthAnchor.constraint(equalTo: left.widthAnchor).isActive = true

        return container
    }

    private func makeShiftRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6

        let shift = makeKey("shift", style: .special, image: "shift")
        shiftButton = shift
        row.addArrangedSubview(shift)

        let letters = UIStackView()
        letters.axis = .horizontal
        letters.distribution = .fillEqually
        letters.spacing = 6
        for key in ["z", "x", "c", "v", "b", "n", "m"] {
            letters.addArrangedSubview(makeKey(key, style: .letter))
        }
        row.addArrangedSubview(letters)

        let del = makeKey("delete", style: .special, image: "delete.left")
        row.addArrangedSubview(del)

        shift.widthAnchor.constraint(equalTo: del.widthAnchor).isActive = true
        shift.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.115).isActive = true

        return row
    }

    private func makeBottomRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 6

        let mic = makeKey("mic", style: .special, image: "mic")
        micButton = mic
        row.addArrangedSubview(mic)

        if needsInputModeSwitchKey {
            let globe = makeKey("globe", style: .special, image: "globe")
            row.addArrangedSubview(globe)
            globe.widthAnchor.constraint(equalTo: mic.widthAnchor).isActive = true
        }

        let space = makeKey("space", style: .letter, title: "space")
        spaceButton = space
        row.addArrangedSubview(space)

        let ret = makeKey("return", style: .special, title: "return")
        row.addArrangedSubview(ret)

        mic.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.10).isActive = true
        ret.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.22).isActive = true

        return row
    }

    // MARK: - Key factory

    private enum KeyStyle { case letter, special }

    private func makeKey(
        _ id: String,
        style: KeyStyle,
        title: String? = nil,
        image: String? = nil
    ) -> UIButton {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false

        if let image {
            let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
            button.setImage(UIImage(systemName: image, withConfiguration: config), for: .normal)
        } else if let title {
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 16)
        } else {
            button.setTitle(id, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 22)
            letterButtons.append(button)
        }

        button.backgroundColor = style == .letter ? .systemBackground : .systemGray4
        button.setTitleColor(.label, for: .normal)
        button.tintColor = .label
        button.layer.cornerRadius = 5

        button.accessibilityIdentifier = id
        button.addTarget(self, action: #selector(keyTapped(_:)), for: .touchUpInside)

        return button
    }

    // MARK: - Key handling

    @objc private func keyTapped(_ sender: UIButton) {
        guard let key = sender.accessibilityIdentifier else { return }

        switch key {
        case "delete":
            textDocumentProxy.deleteBackward()
        case "shift":
            isShiftEnabled.toggle()
            updateShiftState()
        case "globe":
            advanceToNextInputMode()
        case "return":
            textDocumentProxy.insertText("\n")
        case "space":
            textDocumentProxy.insertText(" ")
        case "mic":
            handleMicTap()
        default:
            let character = isShiftEnabled ? key.uppercased() : key
            textDocumentProxy.insertText(character)
            if isShiftEnabled {
                isShiftEnabled = false
                updateShiftState()
            }
        }

        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    private func updateShiftState() {
        for button in letterButtons {
            guard let key = button.accessibilityIdentifier else { continue }
            button.setTitle(isShiftEnabled ? key.uppercased() : key.lowercased(), for: .normal)
        }
        let imageName = isShiftEnabled ? "shift.fill" : "shift"
        let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        shiftButton?.setImage(UIImage(systemName: imageName, withConfiguration: config), for: .normal)
    }

    // MARK: - Voice transcription

    private func handleMicTap() {
        log.warning("handleMicTap, state=\(String(describing: self.transcriber.state)), hasFullAccess=\(self.hasFullAccess)")
        switch transcriber.state {
        case .idle:
            guard hasFullAccess else {
                showToast("Enable Full Access in Settings > Keyboards")
                return
            }
            updateMicButton(for: .recording)
            updateSpaceStatus(for: .recording)
            transcriber.startRecording()
        case .recording:
            updateMicButton(for: .transcribing)
            updateSpaceStatus(for: .transcribing)
            transcriber.stopAndTranscribe()
        case .transcribing:
            break
        }
    }

    private func observeTranscriberState() {
        stateObservation = Task { [weak self] in
            guard let self else { return }
            var previousState = self.transcriber.state
            var previousText = self.transcriber.transcribedText
            var previousError = self.transcriber.errorMessage

            while !Task.isCancelled {
                let currentState = self.transcriber.state
                let currentText = self.transcriber.transcribedText
                let currentError = self.transcriber.errorMessage

                if let error = currentError, error != previousError {
                    self.showToast(error)
                    previousError = currentError
                }

                if currentState != previousState {
                    self.updateMicButton(for: currentState)
                    self.updateSpaceStatus(for: currentState)

                    if previousState == .transcribing && currentState == .idle {
                        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty && currentText != previousText {
                            log.warning("Inserting transcribed text: \(trimmed.prefix(50), privacy: .public)")
                            self.textDocumentProxy.insertText(trimmed)
                        }
                    }

                    previousState = currentState
                    previousText = currentText
                }

                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func updateMicButton(for state: AudioTranscriber.State) {
        guard let micButton else { return }
        let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        switch state {
        case .idle:
            micButton.setImage(UIImage(systemName: "mic", withConfiguration: config), for: .normal)
            micButton.tintColor = .label
        case .recording:
            micButton.setImage(UIImage(systemName: "mic.fill", withConfiguration: config), for: .normal)
            micButton.tintColor = .systemRed
        case .transcribing:
            micButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: config), for: .normal)
            micButton.tintColor = .label
        }
    }

    private func updateSpaceStatus(for state: AudioTranscriber.State) {
        guard let spaceButton else { return }
        switch state {
        case .idle:
            spaceButton.setTitle("space", for: .normal)
            spaceButton.setTitleColor(.label, for: .normal)
        case .recording:
            spaceButton.setTitle("Recording...", for: .normal)
            spaceButton.setTitleColor(.systemRed, for: .normal)
        case .transcribing:
            spaceButton.setTitle("Transcribing...", for: .normal)
            spaceButton.setTitleColor(.secondaryLabel, for: .normal)
        }
    }

    private func showToast(_ message: String) {
        log.warning("showToast: \(message, privacy: .public)")
        let label = UILabel()
        label.text = message
        label.numberOfLines = 0
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        label.backgroundColor = UIColor.darkGray.withAlphaComponent(0.9)
        label.textAlignment = .center
        label.layer.cornerRadius = 8
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -8)
        ])

        UIView.animate(withDuration: 0.3, delay: 4.0, options: .curveEaseOut) {
            label.alpha = 0
        } completion: { _ in
            label.removeFromSuperview()
        }
    }
}
