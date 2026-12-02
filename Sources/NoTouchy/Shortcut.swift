import AppKit
import Carbon.HIToolbox

/// A key plus the modifiers held with it. The arm and unlock shortcuts are both one of these.
struct Shortcut: Equatable {
    static let relevantModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    static let chord: NSEvent.ModifierFlags = [.control, .option, .command]

    static let defaultArm = Shortcut(keyCode: kVK_ANSI_L, modifiers: chord)
    static let defaultUnlock = Shortcut(keyCode: kVK_ANSI_U, modifiers: [])

    var keyCode: Int
    var modifiers: NSEvent.ModifierFlags

    init(keyCode: Int, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(Shortcut.relevantModifiers)
    }

    init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        self.init(keyCode: Int(event.keyCode), modifiers: event.modifierFlags)
    }

    // MARK: Storage

    init?(stored: Any?) {
        guard let dictionary = stored as? [String: Int],
              let keyCode = dictionary["keyCode"], let modifiers = dictionary["modifiers"] else { return nil }
        self.init(keyCode: keyCode, modifiers: NSEvent.ModifierFlags(rawValue: UInt(modifiers)))
    }

    var stored: [String: Int] {
        ["keyCode": keyCode, "modifiers": Int(modifiers.rawValue)]
    }

    // MARK: Matching

    /// True with ⌃, ⌥ or ⌘ held: a combination no one types by accident.
    var hasChordModifier: Bool { !modifiers.intersection(Shortcut.chord).isEmpty }

    var isFunctionKey: Bool { Shortcut.functionKeys.contains(keyCode) }

    /// A bare key can't be seen while a password field has the keyboard, so the same
    /// key with ⌃⌥⌘ always works too.
    var withChord: Shortcut {
        hasChordModifier ? self : Shortcut(keyCode: keyCode, modifiers: Shortcut.chord)
    }

    var carbonModifiers: Int {
        var result = 0
        if modifiers.contains(.control) { result |= controlKey }
        if modifiers.contains(.option) { result |= optionKey }
        if modifiers.contains(.shift) { result |= shiftKey }
        if modifiers.contains(.command) { result |= cmdKey }
        return result
    }

    func matches(keyCode: Int, flags: CGEventFlags) -> Bool {
        guard keyCode == self.keyCode else { return false }
        var held: NSEvent.ModifierFlags = []
        if flags.contains(.maskControl) { held.insert(.control) }
        if flags.contains(.maskAlternate) { held.insert(.option) }
        if flags.contains(.maskShift) { held.insert(.shift) }
        if flags.contains(.maskCommand) { held.insert(.command) }
        return held == modifiers
    }

    // MARK: Display

    /// "⌃⌥⌘L"
    var display: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + keyName
    }

    /// ["⌃", "⌥", "⌘", "L"]: one entry per key, for drawing as keycaps.
    var keyCaps: [String] {
        display.dropLast(keyName.count).map(String.init) + [keyName]
    }

    var keyName: String {
        if let name = Shortcut.specialKeyNames[keyCode] { return name }
        if let characters = KeyTranslator.asciiCharacters(keyCode: UInt16(keyCode), shift: false, capsLock: false),
           !characters.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return characters.uppercased()
        }
        return "Key \(keyCode)"
    }

    /// What NSMenuItem wants, for keys it can show; nil for the rest.
    var menuKeyEquivalent: String? {
        guard Shortcut.specialKeyNames[keyCode] == nil,
              let characters = KeyTranslator.asciiCharacters(keyCode: UInt16(keyCode), shift: false, capsLock: false),
              characters.count == 1, characters != " " else { return nil }
        return characters.lowercased()
    }

    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private static let specialKeyNames: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌅", kVK_Tab: "⇥",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
}
