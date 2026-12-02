import AppKit
import AVFoundation
import ServiceManagement
import UniformTypeIdentifiers

/// The Settings window: a sidebar (General, Shortcuts, Warning & Alarm, About) beside the
/// chosen pane, each pane a short stack of grouped rows.
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    struct Actions {
        /// The activate hotkey has to be let go while a shortcut is being recorded.
        var suspendArmHotKey: (Bool) -> Void
        /// Registers a new activate shortcut; false if another app already owns it.
        var registerArmShortcut: (Shortcut) -> Bool
        var previewWarning: () -> Void
        var testAlarm: () -> Void
        var requestAccessibility: () -> Void
    }

    private let actions: Actions
    private var root: SettingsRootView!

    // General
    private let accessIcon = NSImageView()
    private let accessStatus = NSTextField(labelWithString: "")
    private let accessButton = NSButton(title: "Grant Access…", target: nil, action: nil)
    private let loginSwitch = NSSwitch()
    private let awakeSwitch = NSSwitch()

    // Shortcuts
    private let armRecorder = ShortcutRecorder(shortcut: Settings.armShortcut)
    private let unlockRecorder = ShortcutRecorder(shortcut: Settings.unlockShortcut)
    private let unlockDetail = SettingsLayout.caption("", width: 330)
    private let shortcutFooter = SettingsLayout.footer()
    private let codeField = NSSecureTextField()
    private let codeFooter = SettingsLayout.footer()

    // On Touch
    private let warningField = NSTextField()
    private let videoName = SettingsLayout.caption("")
    private let builtInButton = NSButton(title: "Use Built-in", target: nil, action: nil)
    private let removeButton = NSButton(title: "Remove", target: nil, action: nil)
    private let clipDetail = SettingsLayout.caption("")
    private let startLabel = NSTextField(labelWithString: "from")
    private let startField = NSTextField()
    private let lengthField = NSTextField()
    private let fadeField = NSTextField()
    private let alarmFooter = SettingsLayout.footer()
    private let volumeSlider = NSSlider(value: 30, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let volumeLabel = NSTextField(labelWithString: "")

    private var refreshTimer: Timer?
    private var durationTask: Task<Void, Never>?

    init(actions: Actions) {
        self.actions = actions
        // The sidebar runs the full height of the window, under the close button.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsLayout.windowWidth, height: 400),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "NoTouchy Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        // An empty toolbar: it deepens the title bar and moves the close button in from
        // the corner, which is what gives the sidebar its margin.
        let toolbar = NSToolbar(identifier: "settings")
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        super.init(window: window)
        window.delegate = self

        // Everything in the sidebar is placed from where the close button really is.
        window.layoutIfNeeded()
        var closeButton = (minX: CGFloat(19), centreFromTop: CGFloat(26))
        if let button = window.standardWindowButton(.closeButton) {
            let frame = button.convert(button.bounds, to: nil)
            closeButton = (min(28, max(12, frame.minX)), min(40, max(14, window.frame.height - frame.midY)))
        }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        root = SettingsRootView(panes: [
            .init(title: "General", symbol: "gearshape.fill", tint: .systemGray, view: generalPane()),
            .init(title: "Shortcuts", symbol: "command", tint: NSColor(white: 0.3, alpha: 1), view: shortcutsPane()),
            .init(title: "Warning & Alarm", symbol: "bell.fill", tint: .systemOrange, view: onTouchPane()),
            .init(title: "About", symbol: "info", tint: .systemBlue, view: aboutPane(version: version), atBottom: true),
        ], appName: "NoTouchy", detail: "Version \(version)",
           contentLeft: closeButton.minX, titleCentre: closeButton.centreFromTop)
        // Read the size first: becoming the content view resizes the root to the window.
        let size = root.frame.size
        window.contentView = root
        window.setContentSize(size)
        reload()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// `pane` is an index into the sidebar; nil keeps whichever pane was last showing.
    func show(pane: Int? = nil) {
        if let pane { root.select(pane) }
        reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)

        refreshTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.reloadAccessibility() }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// Ends any edit in progress, saving it. Called before activating.
    func commitEditing() {
        window?.makeFirstResponder(nil)
    }

    func windowWillClose(_ notification: Notification) {
        commitEditing()
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    static let aboutPaneIndex = 3

    /// Draws the window with each pane selected into "<path>-<n>.png" without showing it.
    /// For checking the layout.
    func renderPanes(to path: String) {
        for index in 0..<root.paneCount {
            root.select(index)
            window?.layoutIfNeeded()
            root.displayIfNeeded()
            guard let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { continue }
            root.cacheDisplay(in: root.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "\(path)-\(index + 1).png"))
        }
    }

    // MARK: Panes

    private func wire(_ control: NSControl, _ action: Selector, label: String? = nil) {
        control.target = self
        control.action = action
        if let label { control.setAccessibilityLabel(label) }
    }

    private func field(_ field: NSTextField, width: CGFloat, _ action: Selector, label: String) {
        wire(field, action, label: label)
        field.bezelStyle = .roundedBezel
        field.controlSize = .large
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    private func generalPane() -> NSView {
        accessIcon.setContentHuggingPriority(.required, for: .horizontal)
        wire(accessButton, #selector(grantAccess))
        wire(loginSwitch, #selector(toggleLogin), label: "Open at login")
        wire(awakeSwitch, #selector(toggleAwake), label: "Keep the Mac awake while active")

        let restore = NSButton(title: "Restore Defaults…", target: self, action: #selector(restoreDefaults))

        return SettingsLayout.pane([
            SettingsLayout.section("Permission", rows: [
                SettingsLayout.row("Accessibility",
                                   detail: SettingsLayout.caption("macOS asks for this before any app can block the keyboard and mouse.", width: 390),
                                   [accessIcon, accessStatus, accessButton]),
            ]),
            SettingsLayout.section("App", rows: [
                SettingsLayout.row("Open at login", [loginSwitch]),
                SettingsLayout.row("Keep the Mac awake while active",
                                   detail: SettingsLayout.caption("So downloads, builds and other long jobs carry on.", width: 340),
                                   [awakeSwitch]),
            ]),
            restore,
        ])
    }

    private func shortcutsPane() -> NSView {
        armRecorder.setAccessibilityLabel("Activate shortcut")
        armRecorder.validate = { [weak self] candidate in self?.problemWithArm(candidate) }
        armRecorder.onChange = { [weak self] _ in self?.reloadShortcuts() }
        unlockRecorder.setAccessibilityLabel("Deactivate shortcut")
        unlockRecorder.validate = { [weak self] candidate in self?.problemWithUnlock(candidate) }
        unlockRecorder.onChange = { [weak self] shortcut in
            Settings.unlockShortcut = shortcut
            self?.reloadShortcuts()
        }
        for recorder in [armRecorder, unlockRecorder] {
            recorder.onError = { [weak self] problem in self?.show(problem: problem, in: self?.shortcutFooter) }
            recorder.onRecording = { [weak self] recording in
                self?.actions.suspendArmHotKey(recording)
                if recording { self?.reloadShortcuts() }
            }
        }

        codeField.placeholderString = "None"
        field(codeField, width: 150, #selector(codeChanged), label: "Passcode")

        let forgot = SettingsLayout.note(symbol: "lock",
                                         "Forgot both? Lock the Mac (pressing Touch ID does it) and sign back in. Locking always deactivates NoTouchy.")

        return SettingsLayout.pane([
            SettingsLayout.section("Keyboard", rows: [
                SettingsLayout.row("Activate", detail: SettingsLayout.caption("Starts blocking the keyboard and mouse. Works from any app.", width: 330), [armRecorder]),
                SettingsLayout.row("Deactivate", detail: unlockDetail, [unlockRecorder]),
            ], footer: shortcutFooter),
            SettingsLayout.section(rows: [
                SettingsLayout.row("Passcode",
                                   detail: SettingsLayout.caption("Optional. A second way to deactivate: type it.", width: 300),
                                   [codeField]),
            ], footer: codeFooter),
            forgot,
        ])
    }

    private func onTouchPane() -> NSView {
        warningField.placeholderString = Settings.defaultWarningText.replacingOccurrences(of: "\n", with: " ")
        field(warningField, width: 250, #selector(warningChanged), label: "Warning message")
        let preview = NSButton(title: "Preview", target: self, action: #selector(previewWarning))

        videoName.maximumNumberOfLines = 1
        videoName.lineBreakMode = .byTruncatingMiddle
        videoName.widthAnchor.constraint(lessThanOrEqualToConstant: 230).isActive = true
        let choose = NSButton(title: "Choose…", target: self, action: #selector(chooseVideo))
        wire(builtInButton, #selector(useBuiltInVideo))
        wire(removeButton, #selector(removeVideo))

        field(startField, width: 68, #selector(clipChanged), label: "Clip start")
        field(lengthField, width: 56, #selector(clipChanged), label: "Clip length in seconds")
        field(fadeField, width: 56, #selector(fadeChanged), label: "Fade out in seconds")
        // Short numbers read better in the middle of their box than hard against one edge.
        for number in [startField, lengthField, fadeField] { number.alignment = .center }

        wire(volumeSlider, #selector(volumeChanged), label: "Alarm volume")
        volumeSlider.isContinuous = true
        volumeSlider.widthAnchor.constraint(equalToConstant: 140).isActive = true
        volumeLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        volumeLabel.alignment = .right
        volumeLabel.widthAnchor.constraint(equalToConstant: 40).isActive = true

        let test = NSButton(title: "Preview Alarm", target: self, action: #selector(testAlarm))
        let testRow = NSStackView(views: [test, SettingsLayout.caption("Esc stops the preview.")])
        testRow.spacing = 8

        func unit(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

        return SettingsLayout.pane([
            SettingsLayout.section("Warning", caption: "The first touch of the keyboard or mouse shows this message full screen.", rows: [
                SettingsLayout.row("Message", [warningField, preview]),
            ]),
            SettingsLayout.section("Alarm", caption: "If they touch again, your video plays full screen with sound.", rows: [
                SettingsLayout.row("Video", detail: videoName, [choose, builtInButton, removeButton]),
                SettingsLayout.row("Clip", detail: clipDetail,
                                   [startLabel, startField, unit("for"), lengthField, unit("sec")]),
                SettingsLayout.row("Fade out", [fadeField, unit("sec")]),
                SettingsLayout.row("Volume",
                                   detail: SettingsLayout.caption("Mac volume during the alarm, restored after.", width: 270),
                                   [volumeSlider, volumeLabel]),
            ], footer: alarmFooter),
            testRow,
        ])
    }

    private func aboutPane(version: String) -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let name = NSTextField(labelWithString: "NoTouchy")
        name.font = .systemFont(ofSize: 22, weight: .semibold)
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        let versionLabel = NSTextField(labelWithString: "Version \(version) (\(build))")
        versionLabel.textColor = .secondaryLabelColor
        let summary = SettingsLayout.caption(
            "Keeps hands off your Mac while it works. The first touch gets a warning; touch again and the alarm plays.",
            width: 300)
        summary.alignment = .center

        let column = NSStackView(views: [icon, name, versionLabel, summary])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = 6
        column.setCustomSpacing(12, after: icon)
        column.setCustomSpacing(12, after: versionLabel)
        column.edgeInsets = NSEdgeInsets(top: 40, left: 0, bottom: 0, right: 0)
        column.widthAnchor.constraint(equalToConstant: SettingsLayout.contentWidth).isActive = true
        return column
    }

    // MARK: Showing current values

    func reload() {
        reloadAccessibility()
        loginSwitch.state = SMAppService.mainApp.status == .enabled ? .on : .off
        awakeSwitch.state = Settings.keepAwake ? .on : .off

        reloadShortcuts()
        codeField.stringValue = Settings.unlockCode
        reloadCodeFooter()

        warningField.stringValue = Settings.warningText.replacingOccurrences(of: "\n", with: " ")
        reloadAlarm()
    }

    private func reloadAccessibility() {
        let granted = AXIsProcessTrusted()
        let symbol = granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        accessIcon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        accessIcon.contentTintColor = granted ? .systemGreen : .systemOrange
        accessStatus.stringValue = granted ? "Granted" : "Needed"
        accessStatus.textColor = granted ? .secondaryLabelColor : .labelColor
        accessButton.isHidden = granted
    }

    private func reloadShortcuts() {
        armRecorder.shortcut = Settings.armShortcut
        let unlock = Settings.unlockShortcut
        unlockRecorder.shortcut = unlock
        unlockDetail.stringValue = unlock.hasChordModifier
            ? "Stops the blocking. Only works while active."
            : "Stops the blocking. \(unlock.withChord.display) always works too."
        setHint("Click a shortcut, then press the new keys. Esc cancels.", in: shortcutFooter)
    }

    private func reloadCodeFooter() {
        setHint(Settings.unlockCode.isEmpty
                    ? "At least 4 characters, no spaces. Nothing shows on screen as you type it."
                    : "Nothing shows on screen as you type it. Clear the field to remove the passcode.",
                in: codeFooter)
    }

    private func reloadAlarm() {
        let hasVideo = Settings.videoURL != nil
        videoName.stringValue = Settings.videoName ?? "None"
        videoName.toolTip = Settings.videoName
        builtInButton.isHidden = Settings.bundledVideoURL == nil || !(Settings.hasCustomVideo || !hasVideo)
        removeButton.isHidden = !hasVideo

        startField.stringValue = Settings.formatTime(Settings.alarmStart)
        startField.isHidden = !hasVideo
        startLabel.isHidden = !hasVideo
        lengthField.stringValue = Settings.formatSeconds(Settings.alarmSeconds)
        fadeField.stringValue = Settings.formatSeconds(Settings.alarmFade)
        fadeField.isEnabled = hasVideo
        volumeSlider.integerValue = Settings.alarmVolume
        volumeLabel.stringValue = "\(Settings.alarmVolume)%"

        durationTask?.cancel()
        if let url = Settings.videoURL {
            clipDetail.stringValue = "The part of the video to play."
            setHint("Start is minutes:seconds, like 2:16 or 2:15.9. A clip that runs past the end of the video starts over.",
                    in: alarmFooter)
            durationTask = Task { @MainActor [weak self] in
                guard let duration = try? await AVURLAsset(url: url).load(.duration).seconds,
                      duration.isFinite, !Task.isCancelled else { return }
                self?.clipDetail.stringValue = "The video is \(Settings.formatTime(duration.rounded(.down))) long."
            }
        } else {
            clipDetail.stringValue = "How long the alarm lasts."
            setHint("With no video, the alarm flashes red and beeps.", in: alarmFooter)
        }
    }

    /// Footers double as the place a rejected entry is explained: icon, colour and words.
    private func show(problem: String, in label: NSTextField?) {
        label?.stringValue = "⚠︎ " + problem
        label?.textColor = .systemRed
    }

    private func setHint(_ text: String, in label: NSTextField) {
        label.stringValue = text
        label.textColor = .secondaryLabelColor
    }

    // MARK: Shortcuts

    private func problemWithArm(_ candidate: Shortcut) -> String? {
        guard candidate.hasChordModifier || candidate.isFunctionKey else {
            return "The activate shortcut works in every app, so it needs ⌃, ⌥ or ⌘ (or to be a function key)."
        }
        let unlock = Settings.unlockShortcut
        guard candidate != unlock, candidate != unlock.withChord else {
            return "\(candidate.display) already deactivates. Pick something different to activate."
        }
        guard actions.registerArmShortcut(candidate) else {
            return "\(candidate.display) is taken by another app. Try a different combination."
        }
        return nil
    }

    private func problemWithUnlock(_ candidate: Shortcut) -> String? {
        let arm = Settings.armShortcut
        guard candidate != arm, candidate.withChord != arm else {
            return "\(candidate.withChord.display) already activates. Pick a different key to deactivate."
        }
        return nil
    }

    @objc private func codeChanged() {
        let code = codeField.stringValue
        guard code != Settings.unlockCode else { return }
        if code.isEmpty || Settings.isValidCode(code) {
            Settings.unlockCode = code
            reloadCodeFooter()
        } else {
            NSSound.beep()
            codeField.stringValue = Settings.unlockCode
            show(problem: "Not saved. Use at least 4 letters, numbers or symbols, with no spaces or accented characters.",
                 in: codeFooter)
        }
    }

    // MARK: General

    @objc private func grantAccess() { actions.requestAccessibility() }

    @objc private func toggleAwake() { Settings.keepAwake = awakeSwitch.state == .on }

    @objc private func toggleLogin() {
        do {
            if loginSwitch.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginSwitch.state = SMAppService.mainApp.status == .enabled ? .on : .off
            guard let window else { return }
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login item"
            alert.informativeText = "\(error.localizedDescription)\n\nMove NoTouchy to the Applications folder and try again, or add it in System Settings → General → Login Items."
            alert.beginSheetModal(for: window)
        }
    }

    // MARK: Warning

    @objc private func warningChanged() {
        Settings.warningText = warningField.stringValue
        warningField.stringValue = Settings.warningText.replacingOccurrences(of: "\n", with: " ")
    }

    @objc private func previewWarning() {
        commitEditing()
        actions.previewWarning()
    }

    // MARK: Alarm

    @objc private func chooseVideo() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose the video the alarm plays"
        panel.prompt = "Use Video"
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try Settings.importVideo(from: url)
            } catch {
                NSAlert(error: error).beginSheetModal(for: window)
            }
            self?.reloadAlarm()
        }
    }

    @objc private func useBuiltInVideo() {
        Settings.removeCustomVideo(useBuiltIn: true)
        reloadAlarm()
    }

    @objc private func removeVideo() {
        Settings.removeCustomVideo(useBuiltIn: false)
        reloadAlarm()
    }

    @objc private func clipChanged() {
        guard let start = Settings.parseTime(startField.stringValue),
              let seconds = Settings.parseTime(lengthField.stringValue), seconds >= 1, seconds <= 600 else {
            NSSound.beep()
            reloadAlarm()
            show(problem: "Not saved. Start is minutes:seconds, like 2:16, and the alarm plays for 1 to 600 seconds.", in: alarmFooter)
            return
        }
        Settings.setClip(start: start, seconds: seconds)
        reloadAlarm()
    }

    @objc private func fadeChanged() {
        guard let fade = Settings.parseTime(fadeField.stringValue) else {
            NSSound.beep()
            reloadAlarm()
            show(problem: "Not saved. The fade is a number of seconds, like 0.7. Use 0 for none.", in: alarmFooter)
            return
        }
        Settings.alarmFade = fade
        reloadAlarm()
    }

    @objc private func volumeChanged() {
        Settings.alarmVolume = volumeSlider.integerValue
        volumeLabel.stringValue = "\(Settings.alarmVolume)%"
    }

    @objc private func testAlarm() {
        commitEditing()
        actions.testAlarm()
    }

    // MARK: Restore

    @objc private func restoreDefaults() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Restore the default settings?"
        alert.informativeText = "The shortcuts go back to \(Shortcut.defaultArm.display) to activate and \(Shortcut.defaultUnlock.display) to deactivate, and the warning message, volume and fade are reset. Your alarm video, its clip and your passcode are kept."
        alert.addButton(withTitle: "Restore Defaults")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            let previousArm = Settings.armShortcut
            Settings.restoreDefaults()
            if !self.actions.registerArmShortcut(.defaultArm) {
                // Another app has taken the default since; keep the one that works.
                _ = self.actions.registerArmShortcut(previousArm)
            }
            self.reload()
        }
    }
}
