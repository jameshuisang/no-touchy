import AppKit
import Carbon.HIToolbox

/// A button showing a shortcut. Click it, press a new combination, and it's recorded.
/// Esc cancels.
final class ShortcutRecorder: NSButton {
    var shortcut: Shortcut {
        didSet { if !isRecording { showShortcut() } }
    }

    /// Returns why a candidate can't be used, or nil to accept it.
    var validate: ((Shortcut) -> String?)?
    var onChange: ((Shortcut) -> Void)?
    var onError: ((String) -> Void)?
    /// Called with true when recording starts and false when it ends.
    var onRecording: ((Bool) -> Void)?

    private(set) var isRecording = false
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?

    init(shortcut: Shortcut) {
        self.shortcut = shortcut
        super.init(frame: .zero)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        font = roundedFont(size: NSFont.systemFontSize, weight: .medium)
        showShortcut()
        target = self
        action = #selector(toggleRecording)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 128).isActive = true
        setAccessibilityLabel("Shortcut")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { endRecording() }

    private func showShortcut() {
        bezelColor = nil
        // The key name stands as one cap; only the modifiers are spread apart.
        let modifiers = Shortcut(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers).display.dropLast(shortcut.keyName.count)
        title = (modifiers.map(String.init) + [shortcut.keyName]).joined(separator: "\u{2009}")
        setAccessibilityValue(shortcut.display)
    }

    @objc private func toggleRecording() {
        if isRecording { endRecording() } else { beginRecording() }
    }

    private func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        // Accent fill and white text: unmistakably waiting for keys.
        bezelColor = .controlAccentColor
        attributedTitle = NSAttributedString(string: "Press keys…", attributes: [
            .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        ])
        onRecording?(true)

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecording else { return event }
            self.record(event)
            return nil
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in self?.endRecording() }
    }

    private func record(_ event: NSEvent) {
        guard let candidate = Shortcut(event: event) else { return }
        if candidate.keyCode == kVK_Escape, candidate.modifiers.isEmpty {
            endRecording()
            return
        }
        if let problem = validate?(candidate) {
            NSSound.beep()
            onError?(problem)
            return
        }
        shortcut = candidate
        endRecording()
        onChange?(candidate)
    }

    private func endRecording() {
        guard isRecording else { return }
        isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        showShortcut()
        onRecording?(false)
    }
}
