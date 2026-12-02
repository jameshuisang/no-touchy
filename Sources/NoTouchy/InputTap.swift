import AppKit
import Carbon.HIToolbox
import NoTouchyCore

/// Intercepts physical keyboard and mouse input for the whole login session and
/// swallows it, reporting each press to `onInput`. Needs Accessibility permission.
final class InputTap {
    var onInput: ((GuardInput) -> Void)?

    /// Until this uptime, key-up and modifier events pass through, so the keys held
    /// down to arm are seen being released by whichever app is in front.
    var passReleasesUntil: TimeInterval = 0

    /// Set when arming. The unlock key works on its own or with ⌃⌥⌘ held.
    var unlockShortcut = Shortcut.defaultUnlock
    var armShortcut = Shortcut.defaultArm

    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    func start() -> Bool {
        if port != nil { return true }

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<InputTap>.fromOpaque(refcon).takeUnretainedValue()
            return tap.shouldSwallow(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: ~CGEventMask(0),
                                           callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        self.source = source
        return true
    }

    func stop() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(port)
        self.port = nil
        self.source = nil
    }

    private func shouldSwallow(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }

        // Hardware events carry pid 0; events posted by software (automation agents,
        // screen sharing) carry the poster's pid. Only a person at the Mac is blocked.
        if event.getIntegerValueField(.eventSourceUnixProcessID) != 0 { return false }

        switch type {
        case .mouseMoved:
            // A bumped desk shouldn't set anything off; the pointer may move, nothing more.
            return false

        case .keyDown:
            let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags
            if unlockShortcut.matches(keyCode: keyCode, flags: flags)
                || unlockShortcut.withChord.matches(keyCode: keyCode, flags: flags) {
                onInput?(.unlockShortcut)
                return true
            }
            // Pressing the arm shortcut again while armed does nothing.
            if armShortcut.matches(keyCode: keyCode, flags: flags) { return true }
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                onInput?(.key(characters(for: event)))
            }
            return true

        case .keyUp, .flagsChanged:
            return ProcessInfo.processInfo.systemUptime >= passReleasesUntil

        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            onInput?(.other)
            return true

        case .leftMouseUp, .rightMouseUp, .otherMouseUp,
             .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return true

        case .scrollWheel:
            let vertical = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            let horizontal = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
            if vertical != 0 || horizontal != 0 { onInput?(.other) }
            return true

        default:
            return shouldSwallowUncommon(rawType: type.rawValue, event: event)
        }
    }

    private func shouldSwallowUncommon(rawType: UInt32, event: CGEvent) -> Bool {
        switch rawType {
        case 14:
            // System-defined; subtype 8 is the media keys (volume, brightness, play).
            guard let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else { return false }
            let isDown = (nsEvent.data1 & 0xFF00) >> 8 == 0x0A
            let isRepeat = nsEvent.data1 & 0x1 == 1
            if isDown && !isRepeat { onInput?(.other) }
            return true
        case 18...20, 29...34:
            // Trackpad gestures and pressure: block quietly, a resting palm isn't a touch.
            return true
        default:
            return false
        }
    }

    private func characters(for event: CGEvent) -> String? {
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        if let ascii = KeyTranslator.asciiCharacters(keyCode: keyCode,
                                                     shift: flags.contains(.maskShift),
                                                     capsLock: flags.contains(.maskAlphaShift)) {
            return ascii
        }
        return NSEvent(cgEvent: event)?.characters
    }
}
