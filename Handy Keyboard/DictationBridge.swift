import Foundation
import os

private let log = Logger(subsystem: "pais.Handy-Keyboard", category: "DictationBridge")

enum DictationBridge {
    static let appGroupID = "group.pais.Handy-Keyboard"

    private enum Key {
        static let command          = "dictation_command"
        static let state            = "dictation_state"
        static let result           = "dictation_result"
        static let error            = "dictation_error"
        static let timestamp        = "dictation_timestamp"
        static let sessionActive    = "session_active"
        static let sessionTimestamp = "session_timestamp"
    }

    private static let sessionTimeout: TimeInterval = 5 * 60

    enum Command: String {
        case start, stop
    }

    enum DictationState: String {
        case idle, recording, transcribing, done, error
    }

    private static var defaults: UserDefaults? {
        let d = UserDefaults(suiteName: appGroupID)
        if d == nil {
            log.error("UserDefaults(suiteName: \(appGroupID)) returned nil! App Group not configured?")
        }
        return d
    }

    // MARK: - Write (containing app side)

    static func setState(_ state: DictationState) {
        defaults?.set(state.rawValue, forKey: Key.state)
        defaults?.set(Date().timeIntervalSince1970, forKey: Key.timestamp)
        defaults?.synchronize()
        log.info("Bridge state → \(state.rawValue)")
    }

    static func setResult(_ text: String) {
        defaults?.set(text, forKey: Key.result)
        setState(.done)
    }

    static func setError(_ message: String) {
        defaults?.set(message, forKey: Key.error)
        setState(.error)
    }

    // MARK: - Write (extension side)

    static func sendStopCommand() {
        defaults?.set(Command.stop.rawValue, forKey: Key.command)
        defaults?.synchronize()
        log.info("Bridge command → stop")
    }

    static func sendStartCommand() {
        defaults?.set(Command.start.rawValue, forKey: Key.command)
        defaults?.synchronize()
        log.info("Bridge command → start")
    }

    // MARK: - Read

    static func currentCommand() -> Command? {
        guard let raw = defaults?.string(forKey: Key.command) else { return nil }
        return Command(rawValue: raw)
    }

    static func currentState() -> DictationState {
        guard let raw = defaults?.string(forKey: Key.state) else { return .idle }
        return DictationState(rawValue: raw) ?? .idle
    }

    static func currentResult() -> String? {
        defaults?.string(forKey: Key.result)
    }

    static func currentError() -> String? {
        defaults?.string(forKey: Key.error)
    }

    static func timestamp() -> TimeInterval {
        defaults?.double(forKey: Key.timestamp) ?? 0
    }

    // MARK: - Session management

    static func setSessionActive(_ active: Bool) {
        let d = defaults
        d?.set(active, forKey: Key.sessionActive)
        d?.set(Date().timeIntervalSince1970, forKey: Key.sessionTimestamp)
        d?.synchronize()
        log.info("Bridge session → \(active ? "active" : "inactive")")
    }

    static func isSessionActive() -> Bool {
        guard let d = defaults else { return false }
        guard d.bool(forKey: Key.sessionActive) else { return false }
        let ts = d.double(forKey: Key.sessionTimestamp)
        guard ts > 0 else { return false }
        return Date().timeIntervalSince1970 - ts < sessionTimeout
    }

    static func touchSession() {
        defaults?.set(Date().timeIntervalSince1970, forKey: Key.sessionTimestamp)
        defaults?.synchronize()
    }

    static func clearCommand() {
        defaults?.removeObject(forKey: Key.command)
        defaults?.synchronize()
    }

    // MARK: - Reset

    static func reset() {
        let d = defaults
        d?.removeObject(forKey: Key.command)
        d?.removeObject(forKey: Key.state)
        d?.removeObject(forKey: Key.result)
        d?.removeObject(forKey: Key.error)
        d?.removeObject(forKey: Key.timestamp)
        d?.removeObject(forKey: Key.sessionActive)
        d?.removeObject(forKey: Key.sessionTimestamp)
        d?.synchronize()
        log.info("Bridge reset")
    }
}
