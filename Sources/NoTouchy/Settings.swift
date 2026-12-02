import Foundation

enum Settings {
    private static let defaults = UserDefaults.standard

    static let defaultWarningText = "NO TOUCHY\nPLEASE"

    static func registerDefaults() {
        defaults.register(defaults: [
            "alarmSeconds": 10.0,
            "alarmStart": 0.0,
            "alarmFade": 0.7,
            "alarmVolume": 30,
            "keepAwake": true,
            "warningText": defaultWarningText,
        ])
    }

    /// Puts the shortcuts, warning message, volume, fade and keep-awake back as shipped.
    /// The alarm video, its clip and the unlock code are left alone.
    static func restoreDefaults() {
        for key in ["armShortcut", "unlockShortcut", "warningText", "alarmVolume", "alarmFade", "keepAwake"] {
            defaults.removeObject(forKey: key)
        }
    }

    /// False only the first time the app runs.
    static var hasLaunchedBefore: Bool {
        get { defaults.bool(forKey: "hasLaunchedBefore") }
        set { defaults.set(newValue, forKey: "hasLaunchedBefore") }
    }

    // MARK: Shortcuts

    /// Arms from anywhere.
    static var armShortcut: Shortcut {
        get { Shortcut(stored: defaults.dictionary(forKey: "armShortcut")) ?? .defaultArm }
        set { defaults.set(newValue.stored, forKey: "armShortcut") }
    }

    /// Unlocks while armed.
    static var unlockShortcut: Shortcut {
        get { Shortcut(stored: defaults.dictionary(forKey: "unlockShortcut")) ?? .defaultUnlock }
        set { defaults.set(newValue.stored, forKey: "unlockShortcut") }
    }

    /// Typed on the keyboard while armed to unlock.
    static var unlockCode: String {
        get { defaults.string(forKey: "unlockCode") ?? "" }
        set { defaults.set(newValue, forKey: "unlockCode") }
    }

    /// The unlock code has to be typeable on any keyboard layout: printable ASCII, no spaces.
    static func isValidCode(_ code: String) -> Bool {
        code.count >= 4 && code.unicodeScalars.allSatisfy { $0.value > 32 && $0.value < 127 }
    }

    // MARK: Behaviour

    /// The first-offence message.
    static var warningText: String {
        get {
            let text = (defaults.string(forKey: "warningText") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? defaultWarningText : text
        }
        set { defaults.set(newValue, forKey: "warningText") }
    }

    /// Whether arming stops the Mac sleeping, so long-running work carries on.
    static var keepAwake: Bool {
        get { defaults.bool(forKey: "keepAwake") }
        set { defaults.set(newValue, forKey: "keepAwake") }
    }

    // MARK: Alarm timing

    /// How long the alarm plays.
    static var alarmSeconds: TimeInterval {
        max(1, defaults.double(forKey: "alarmSeconds"))
    }

    /// Where in the video the alarm starts, in seconds.
    static var alarmStart: TimeInterval {
        max(0, defaults.double(forKey: "alarmStart"))
    }

    /// Sound and picture fade out over this long at the end of the clip.
    static var alarmFade: TimeInterval {
        get { min(alarmSeconds / 2, max(0, defaults.double(forKey: "alarmFade"))) }
        set { defaults.set(newValue, forKey: "alarmFade") }
    }

    static func setClip(start: TimeInterval, seconds: TimeInterval) {
        defaults.set(start, forKey: "alarmStart")
        defaults.set(seconds, forKey: "alarmSeconds")
    }

    /// "2:16" or "2:15.9" for display and editing.
    static func formatTime(_ seconds: TimeInterval) -> String {
        let tenths = Int((seconds * 10).rounded())
        let base = String(format: "%d:%02d", tenths / 600, (tenths / 10) % 60)
        return tenths % 10 == 0 ? base : base + ".\(tenths % 10)"
    }

    /// "42.1" or "10" for display and editing.
    static func formatSeconds(_ seconds: TimeInterval) -> String {
        String(format: "%g", (seconds * 10).rounded() / 10)
    }

    /// Accepts "2:16", "2:15.9" or plain seconds.
    static func parseTime(_ text: String) -> TimeInterval? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let seconds = Double(parts[parts.count - 1]),
              seconds >= 0, seconds.isFinite else { return nil }
        if parts.count == 1 { return seconds }
        guard let minutes = Int(parts[0]), minutes >= 0, seconds < 60 else { return nil }
        return Double(minutes) * 60 + seconds
    }

    /// System output volume during the alarm, 0–100.
    static var alarmVolume: Int {
        get { min(100, max(0, defaults.integer(forKey: "alarmVolume"))) }
        set { defaults.set(newValue, forKey: "alarmVolume") }
    }

    // MARK: Alarm video

    /// A video shipped inside the app as Resources/DefaultAlarm.<ext>, if the build included one.
    static var bundledVideoURL: URL? {
        guard let folder = Bundle.main.resourceURL,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return nil }
        return files.first { $0.deletingPathExtension().lastPathComponent == "DefaultAlarm" }
    }

    private static var customVideoURL: URL? {
        guard let path = defaults.string(forKey: "videoPath"),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    static var hasCustomVideo: Bool { customVideoURL != nil }

    /// The user's video, else the bundled one unless they chose to have none.
    static var videoURL: URL? {
        if let custom = customVideoURL { return custom }
        return defaults.bool(forKey: "noVideo") ? nil : bundledVideoURL
    }

    static var videoName: String? {
        if customVideoURL != nil {
            return defaults.string(forKey: "videoName") ?? customVideoURL?.lastPathComponent
        }
        return videoURL == nil ? nil : "Built-in video"
    }

    private static func videoFolder() throws -> URL {
        let fm = FileManager.default
        let folder = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                appropriateFor: nil, create: true)
            .appendingPathComponent("NoTouchy", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Copies the chosen video into Application Support so it survives the original moving.
    static func importVideo(from source: URL) throws {
        let fm = FileManager.default
        let folder = try videoFolder()
        let ext = source.pathExtension.isEmpty ? "mp4" : source.pathExtension
        let destination = folder.appendingPathComponent("alarm.\(ext)")
        // Copy to a temporary name first, so a failed copy leaves the current video in place.
        let staging = folder.appendingPathComponent("incoming-\(UUID().uuidString).\(ext)")
        try fm.copyItem(at: source, to: staging)
        deleteCustomVideoFile()
        try? fm.removeItem(at: destination)
        try fm.moveItem(at: staging, to: destination)

        defaults.set(destination.path, forKey: "videoPath")
        defaults.set(source.lastPathComponent, forKey: "videoName")
        defaults.set(false, forKey: "noVideo")
        // A clip cut for the old video means nothing in the new one.
        setClip(start: 0, seconds: 10)
    }

    /// Drops the user's video. With `useBuiltIn` the bundled one (if any) takes over;
    /// without, the alarm flashes and beeps.
    static func removeCustomVideo(useBuiltIn: Bool) {
        if hasCustomVideo { setClip(start: 0, seconds: 10) }
        deleteCustomVideoFile()
        defaults.removeObject(forKey: "videoPath")
        defaults.removeObject(forKey: "videoName")
        defaults.set(!useBuiltIn, forKey: "noVideo")
    }

    private static func deleteCustomVideoFile() {
        guard let previous = customVideoURL, let folder = try? videoFolder(),
              previous.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: previous)
    }
}
