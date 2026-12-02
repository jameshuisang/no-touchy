import Foundation

/// One physical input seen while armed.
public enum GuardInput: Equatable {
    /// A key press and the characters it produces (nil for keys that produce none).
    case key(String?)
    /// A click, scroll, or media key.
    case other
    /// The owner's unlock shortcut.
    case unlockShortcut
}

public enum GuardAction: Equatable {
    case ignore
    case showWarning
    case playAlarm
    case disarm
}

/// Decides what each input means while the Mac is armed: part of the unlock code,
/// a first offence (warning), or a repeat offence (alarm). After each alarm the
/// cycle starts over, for as long as the Mac stays armed.
public struct GuardStateMachine {
    public struct Timing {
        /// Inputs right after arming are ignored, so releasing the hotkey never counts.
        public var armGrace: TimeInterval = 1.0
        /// After the warning appears, inputs are ignored this long so it can be read
        /// before the next touch counts as "doing it again".
        public var warningGrace: TimeInterval = 1.5
        /// While the alarm plays, further inputs don't restart it.
        public var alarmDuration: TimeInterval = 10
        /// After this long with no touching, the next touch gets a fresh warning.
        public var strikeReset: TimeInterval = 20

        public init() {}
    }

    private let code: [Character]
    private let timing: Timing
    private let armedAt: TimeInterval

    private var typed: [Character] = []
    private var warnedAt: TimeInterval?
    private var lastStrikeAt: TimeInterval?
    private var alarmUntil: TimeInterval?

    public init(code: String, armedAt: TimeInterval, timing: Timing = Timing()) {
        self.code = Array(code)
        self.armedAt = armedAt
        self.timing = timing
    }

    public mutating func handle(_ input: GuardInput, at now: TimeInterval) -> GuardAction {
        if input == .unlockShortcut { return .disarm }
        if case .key(let characters?) = input, !code.isEmpty {
            typed.append(contentsOf: characters)
            if typed.count > code.count {
                typed.removeFirst(typed.count - code.count)
            }
            if typed == code { return .disarm }
            if isPartwayThroughCode { return .ignore }
        }
        return strike(at: now)
    }

    /// Call when the alarm stops, whether it ran out or was cut short. The guard stays
    /// armed and the next touch is treated as a first one again: warning, then alarm.
    public mutating func alarmEnded() {
        alarmUntil = nil
        warnedAt = nil
    }

    /// True when the most recent keys are the start of the unlock code.
    private var isPartwayThroughCode: Bool {
        guard code.count > 1, !typed.isEmpty else { return false }
        for length in stride(from: min(typed.count, code.count - 1), through: 1, by: -1)
        where typed.suffix(length).elementsEqual(code.prefix(length)) {
            return true
        }
        return false
    }

    private mutating func strike(at now: TimeInterval) -> GuardAction {
        if now - armedAt < timing.armGrace { return .ignore }

        if let alarmUntil {
            if now < alarmUntil {
                lastStrikeAt = now
                return .ignore
            }
            // The alarm has run its course: the cycle starts over with a warning.
            alarmEnded()
        }
        if let lastStrikeAt, now - lastStrikeAt > timing.strikeReset {
            warnedAt = nil
        }
        lastStrikeAt = now

        guard let warnedAt else {
            self.warnedAt = now
            return .showWarning
        }
        if now - warnedAt < timing.warningGrace { return .ignore }

        alarmUntil = now + timing.alarmDuration
        return .playAlarm
    }
}
