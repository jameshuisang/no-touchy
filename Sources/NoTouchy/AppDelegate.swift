import AppKit
import Carbon.HIToolbox
import NoTouchyCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    /// The unlock shortcut with ⌃⌥⌘ held, registered only while armed. The input tap
    /// normally sees the unlock key itself; this covers the case where a focused
    /// password field hides keys from the tap.
    private var unlockHotKey: HotKey?
    /// Esc, registered only while a test alarm plays.
    private var stopTestHotKey: HotKey?
    private var settingsWindow: SettingsWindowController?
    private var armHotKeySuspended = false

    private let tap = InputTap()
    private let warning = WarningOverlay()
    private let toast = Toast()
    private let alarm = Alarm()

    /// Non-nil exactly while armed.
    private var machine: GuardStateMachine?
    private var awakeActivity: NSObjectProtocol?
    private var isPrompting = false

    private var isArmed: Bool { machine != nil }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()
        renderSettingsIfRequested()
        quitIfAlreadyRunning()
        installMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusIcon()

        tap.onInput = { [weak self] input in self?.handle(input) }
        alarm.onStop = { [weak self] in
            self?.stopTestHotKey = nil
            // Still active: the next touch starts the cycle over with a warning.
            self?.machine?.alarmEnded()
        }

        let armRegistered = registerArmShortcut(Settings.armShortcut)

        // Locking the Mac hands protection to the real lock screen, and is the way
        // back in if the unlock shortcut and code are forgotten.
        let center = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                self?.silence()
                self?.disarm(announce: false)
            }
        }
        // Nothing should keep playing to a screen nobody can see: the screen saver,
        // the display or the Mac going to sleep, or another user taking over the screen.
        center.addObserver(forName: Notification.Name("com.apple.screensaver.didstart"), object: nil, queue: .main) { [weak self] _ in
            self?.silence()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.silence() }
        }

        runLaunchTestsIfRequested()
        let testing = UserDefaults.standard.bool(forKey: "testAlarm") || UserDefaults.standard.bool(forKey: "testWarning")
        if !Settings.hasLaunchedBefore {
            // First run: the Settings window explains the permission and shows the shortcuts.
            Settings.hasLaunchedBefore = true
            if !testing { showSettings() }
        } else if !armRegistered {
            toast.show("NoTouchy: \(Settings.armShortcut.display) is taken by another app. Change it in Settings.", for: 4)
        } else if !testing {
            toast.show("NoTouchy is in the menu bar  ·  \(Settings.armShortcut.display) to activate", for: 2.5)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Quitting mid-alarm must still put the volume back.
        disarm(announce: false)
        alarm.stop()
    }

    /// Stops the alarm (putting the volume back) and takes down the warning, whether or
    /// not NoTouchy is active: a preview can be playing when the Mac is locked too.
    private func silence() {
        alarm.stop()
        warning.hide(animated: false)
    }

    private func quitIfAlreadyRunning() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0 != NSRunningApplication.current }
        if !others.isEmpty { exit(0) }
    }

    /// Never shown (the app has no Dock icon), but it's what makes ⌘C, ⌘V, ⌘W and ⌘,
    /// work in the Settings window.
    private func installMainMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About NoTouchy", action: #selector(showAbout), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Quit NoTouchy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(withTitle: "NoTouchy", action: nil, keyEquivalent: "").submenu = appMenu

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = window

        NSApp.mainMenu = main
    }

    /// `-renderSettings /path/prefix` draws each Settings tab into prefix-1.png,
    /// prefix-2.png… without showing anything, then quits. For checking the layout.
    private func renderSettingsIfRequested() {
        guard let path = UserDefaults.standard.string(forKey: "renderSettings") else { return }
        let noActions = SettingsWindowController.Actions(
            suspendArmHotKey: { _ in }, registerArmShortcut: { _ in false },
            previewWarning: {}, testAlarm: {}, requestAccessibility: {})
        SettingsWindowController(actions: noActions).renderPanes(to: path)
        let toasts = [
            Toast.makePill("NoTouchy activated", then: [.text("Press"), .keys(["U"]), .text("to deactivate")],
                           icon: StatusIcon.image(armed: true)),
            Toast.makePill("NoTouchy activated", then: [.text("Press"), .keys(["⌃", "⌥", "⌘", "F12"]), .text("to deactivate")],
                           icon: StatusIcon.image(armed: true)),
            Toast.makePill("NoTouchy deactivated", then: [], icon: StatusIcon.image(armed: false)),
        ]
        for (index, card) in toasts.enumerated() {
            // On a mid-grey backdrop, standing in for whatever is on screen behind it.
            let backdrop = FillView(NSColor(white: 0.55, alpha: 1))
            backdrop.frame = card.frame.insetBy(dx: -24, dy: -20)
            card.setFrameOrigin(NSPoint(x: 24, y: 20))
            backdrop.addSubview(card)
            backdrop.frame.origin = .zero
            backdrop.layoutSubtreeIfNeeded()
            if let rep = backdrop.bitmapImageRepForCachingDisplay(in: backdrop.bounds) {
                backdrop.cacheDisplay(in: backdrop.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(path)-toast-\(index + 1).png"))
            }
        }
        exit(0)
    }

    /// `-testWarning YES`, `-testAlarm YES`, `-quitAfterTest YES` on the command line.
    private func runLaunchTestsIfRequested() {
        let args = UserDefaults.standard
        var delay: TimeInterval = 0
        if args.bool(forKey: "testWarning") {
            warning.show(text: Settings.warningText)
            delay += 4.5
        }
        if args.bool(forKey: "testAlarm") {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in playAlarm() }
            delay += Settings.alarmSeconds + 0.5
        }
        if args.bool(forKey: "quitAfterTest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { NSApp.terminate(nil) }
        }
    }

    // MARK: Shortcuts

    /// Makes `shortcut` the arm hotkey and saves it. On failure (another app owns it)
    /// the saved shortcut stays as it was.
    @discardableResult
    private func registerArmShortcut(_ shortcut: Shortcut) -> Bool {
        // Let go of the current one first: the same combination can't be registered twice.
        hotKey = nil
        if let registered = makeArmHotKey(shortcut) {
            hotKey = registered
            Settings.armShortcut = shortcut
            return true
        }
        if !armHotKeySuspended { hotKey = makeArmHotKey(Settings.armShortcut) }
        return false
    }

    private func makeArmHotKey(_ shortcut: Shortcut) -> HotKey? {
        HotKey(id: 1, keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) { [weak self] in
            self?.hotKeyPressed()
        }
    }

    /// While a shortcut is being recorded the arm hotkey is released, so pressing
    /// the current combination records it instead of arming.
    private func suspendArmHotKey(_ suspended: Bool) {
        armHotKeySuspended = suspended
        if suspended {
            hotKey = nil
        } else if hotKey == nil {
            hotKey = makeArmHotKey(Settings.armShortcut)
        }
    }

    // MARK: Menu

    /// Four groups, top to bottom: the one thing the app does, trying out what a
    /// stranger would see, the app's own windows, and quitting.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        // Until the permission is granted nothing else works, so it comes first.
        if !AXIsProcessTrusted() {
            let grant = menu.addItem(withTitle: "Allow Accessibility Access…",
                                     action: #selector(requestAccessibility), keyEquivalent: "")
            grant.target = self
            addDetail("NoTouchy needs this to block the keyboard and mouse", under: grant, in: menu)
            menu.addItem(.separator())
        }

        let armShortcut = Settings.armShortcut
        let arm: NSMenuItem
        if let key = armShortcut.menuKeyEquivalent {
            arm = menu.addItem(withTitle: "Activate NoTouchy", action: #selector(armFromMenu), keyEquivalent: key)
            arm.keyEquivalentModifierMask = armShortcut.modifiers
        } else {
            arm = menu.addItem(withTitle: "Activate NoTouchy  (\(armShortcut.display))", action: #selector(armFromMenu), keyEquivalent: "")
        }
        arm.target = self

        menu.addItem(.separator())
        let grouped: Bool
        if #available(macOS 14.0, *) {
            menu.addItem(.sectionHeader(title: "Preview"))
            grouped = true
        } else {
            grouped = false
        }
        menu.addItem(withTitle: grouped ? "Warning" : "Preview Warning",
                     action: #selector(testWarning), keyEquivalent: "").target = self
        if alarm.isPlaying {
            menu.addItem(withTitle: "Stop Alarm", action: #selector(stopAlarm), keyEquivalent: "").target = self
        } else {
            menu.addItem(withTitle: grouped ? "Alarm" : "Preview Alarm",
                         action: #selector(testAlarm), keyEquivalent: "").target = self
        }

        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "About NoTouchy", action: #selector(showAbout), keyEquivalent: "").target = self

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit NoTouchy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    /// A line of small grey text under a menu item; on older systems, a greyed-out item below it.
    private func addDetail(_ text: String, under item: NSMenuItem, in menu: NSMenu) {
        if #available(macOS 14.4, *) {
            item.subtitle = text
        } else {
            menu.addItem(withTitle: text, action: nil, keyEquivalent: "").isEnabled = false
        }
    }

    private func updateStatusIcon() {
        statusItem.button?.image = StatusIcon.image(armed: isArmed)
    }

    @objc private func armFromMenu() { arm() }
    @objc private func testWarning() { warning.show(text: Settings.warningText) }
    @objc private func testAlarm() { playAlarm(stoppableWithEscape: true) }
    @objc private func stopAlarm() { alarm.stop() }

    @objc private func showSettings() { openSettings(pane: nil) }

    private func openSettings(pane: Int?) {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(actions: .init(
                suspendArmHotKey: { [weak self] in self?.suspendArmHotKey($0) },
                registerArmShortcut: { [weak self] in self?.registerArmShortcut($0) ?? false },
                previewWarning: { [weak self] in self?.testWarning() },
                testAlarm: { [weak self] in self?.testAlarm() },
                requestAccessibility: { [weak self] in self?.requestAccessibility() }))
        }
        settingsWindow?.show(pane: pane)
    }

    @objc private func showAbout() { openSettings(pane: SettingsWindowController.aboutPaneIndex) }

    @objc private func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Arming

    private func hotKeyPressed() {
        // The hotkey only arms. Pressed again while armed it does nothing.
        if !isArmed, !isPrompting {
            arm()
        }
    }

    private func arm() {
        guard !isArmed else { return }

        guard AXIsProcessTrusted(), tap.start() else {
            explainAccessibility()
            return
        }

        // Saves a half-typed setting, and takes the keyboard out of the unlock code
        // field, which as a password field would hide keys from the tap.
        settingsWindow?.commitEditing()
        alarm.stop()
        warning.hide(animated: false)

        var timing = GuardStateMachine.Timing()
        // A second longer than the clip: the alarm stopping is what restarts the cycle, and
        // this only has to cover the moment the video takes to start.
        timing.alarmDuration = Settings.alarmSeconds + 1
        machine = GuardStateMachine(code: Settings.unlockCode, armedAt: now, timing: timing)
        tap.passReleasesUntil = now + timing.armGrace
        let unlock = Settings.unlockShortcut
        tap.unlockShortcut = unlock
        tap.armShortcut = Settings.armShortcut
        let backup = unlock.withChord
        unlockHotKey = HotKey(id: 2, keyCode: backup.keyCode, modifiers: backup.carbonModifiers) { [weak self] in
            DispatchQueue.main.async { self?.disarm(announce: true) }
        }

        if Settings.keepAwake {
            // Agents keep running: no idle sleep, no screen saver, no idle lock.
            awakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
                reason: "NoTouchy is active")
        }

        updateStatusIcon()
        if IsSecureEventInputEnabled() {
            // A focused password field makes macOS hide keystrokes from every other app.
            toast.show("NoTouchy activated",
                       then: [.text("the keyboard isn't blocked while a password field is focused")],
                       icon: StatusIcon.image(armed: true))
        } else {
            // What just happened and the way back out, in one line.
            toast.show("NoTouchy activated",
                       then: [.text("Press"), .keys(unlock.keyCaps), .text("to deactivate")],
                       icon: StatusIcon.image(armed: true))
        }
    }

    private func disarm(announce: Bool) {
        guard isArmed else { return }
        machine = nil
        unlockHotKey = nil
        tap.stop()
        alarm.stop()
        warning.hide(animated: false)
        if let awakeActivity { ProcessInfo.processInfo.endActivity(awakeActivity) }
        awakeActivity = nil
        updateStatusIcon()
        if announce { toast.show("NoTouchy deactivated", icon: StatusIcon.image(armed: false)) }
    }

    /// Called from inside the event tap for every blocked press, so UI work is deferred.
    private func handle(_ input: GuardInput) {
        guard var machine else { return }
        let action = machine.handle(input, at: now)
        self.machine = machine

        switch action {
        case .ignore:
            break
        case .showWarning:
            DispatchQueue.main.async { [self] in
                if isArmed { warning.show(text: Settings.warningText) }
            }
        case .playAlarm:
            DispatchQueue.main.async { [self] in
                if isArmed { playAlarm() }
            }
        case .disarm:
            DispatchQueue.main.async { [self] in disarm(announce: true) }
        }
    }

    /// A test alarm (not armed, so the keyboard isn't blocked) can be cut short with Esc.
    private func playAlarm(stoppableWithEscape: Bool = false) {
        warning.hide(animated: false)
        alarm.play(video: Settings.videoURL, start: Settings.alarmStart, seconds: Settings.alarmSeconds,
                   fade: Settings.alarmFade, volumePercent: Settings.alarmVolume)
        // After play(), which ends any alarm already running and its Esc hotkey with it.
        if stoppableWithEscape {
            stopTestHotKey = HotKey(id: 3, keyCode: kVK_Escape, modifiers: 0) { [weak self] in
                DispatchQueue.main.async { self?.alarm.stop() }
            }
        }
    }

    // MARK: Prompts

    private func explainAccessibility() {
        isPrompting = true
        defer { isPrompting = false }
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "NoTouchy needs Accessibility access"
        alert.informativeText = "Blocking the keyboard and mouse while active requires it. Turn on NoTouchy in System Settings → Privacy & Security → Accessibility, then activate again."
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            requestAccessibility()
        }
    }
}
