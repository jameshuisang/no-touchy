import AppKit
import AVFoundation

/// The repeat-offence alarm: the chosen video full screen with sound at a fixed
/// system volume for a fixed time. With no usable video it flashes and beeps instead.
final class Alarm {
    private(set) var isPlaying = false
    /// Called whenever the alarm ends, by timer or by `stop()`.
    var onStop: (() -> Void)?

    private var windows: [OverlayWindow] = []
    private var player: AVPlayer?
    private var loopObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var stopTimer: Timer?
    private var fadeStartTimer: Timer?
    private var fadeTimer: Timer?
    private var flashTimer: Timer?
    private var savedVolume: SystemVolume.State?
    private var length: TimeInterval = 0
    private var countdownStarted = false

    /// Plays `seconds` of the video from `start`, fading out over the last `fade` seconds.
    func play(video: URL?, start: TimeInterval, seconds: TimeInterval, fade: TimeInterval, volumePercent: Int) {
        stop()
        isPlaying = true
        length = seconds
        countdownStarted = false

        let level = Float32(volumePercent) / 100
        savedVolume = SystemVolume.current()
        let systemVolumeSet = SystemVolume.apply(.init(volume: level, muted: false))

        if let video {
            startVideo(video, at: start, fade: fade, playerVolume: systemVolumeSet ? 1 : level)
        } else {
            startFallback()
        }
    }

    func stop() {
        guard isPlaying else { return }
        isPlaying = false

        [stopTimer, fadeStartTimer, fadeTimer].forEach { $0?.invalidate() }
        stopTimer = nil
        fadeStartTimer = nil
        fadeTimer = nil
        tearDownContent()

        if let savedVolume { SystemVolume.apply(savedVolume) }
        savedVolume = nil
        onStop?()
    }

    private func tearDownContent() {
        flashTimer?.invalidate()
        flashTimer = nil
        statusObservation = nil
        if let loopObserver { NotificationCenter.default.removeObserver(loopObserver) }
        loopObserver = nil
        player?.pause()
        player = nil
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }

    /// The clock starts when playback does, so the clip ends at the same point in
    /// the video however long loading took.
    private func beginCountdown(fade: TimeInterval) {
        guard isPlaying, !countdownStarted else { return }
        countdownStarted = true

        let stop = Timer(timeInterval: length, repeats: false) { [weak self] _ in self?.stop() }
        RunLoop.main.add(stop, forMode: .common)
        stopTimer = stop

        guard fade > 0, fade < length else { return }
        let fadeStart = Timer(timeInterval: length - fade, repeats: false) { [weak self] _ in
            self?.fadeOut(over: fade)
        }
        RunLoop.main.add(fadeStart, forMode: .common)
        fadeStartTimer = fadeStart
    }

    private func fadeOut(over duration: TimeInterval) {
        let startVolume = player?.volume ?? 1
        let began = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            let remaining = max(0, 1 - (ProcessInfo.processInfo.systemUptime - began) / duration)
            self.player?.volume = startVolume * Float(remaining)
            self.windows.forEach { $0.alphaValue = CGFloat(remaining) }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    private func startVideo(_ url: URL, at start: TimeInterval, fade: TimeInterval, playerVolume: Float) {
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.volume = playerVolume
        player.actionAtItemEnd = .none
        self.player = player

        // A clip that runs past the end of the video starts over from the top.
        loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak player] _ in
            player?.seek(to: .zero)
            player?.play()
        }
        // A file that can't be decoded falls back to the flashing alarm.
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async {
                guard let self, self.isPlaying, self.player === player else { return }
                self.tearDownContent()
                self.startFallback()
            }
        }

        for screen in NSScreen.screens {
            let window = OverlayWindow(frame: screen.frame)
            let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.black.cgColor

            let layer = AVPlayerLayer(player: player)
            layer.frame = view.bounds
            layer.videoGravity = .resizeAspect
            layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            view.layer?.addSublayer(layer)

            window.contentView = view
            window.orderFrontRegardless()
            windows.append(window)
        }

        // Exact seek: the clip is cut to the music, so "near enough" isn't.
        let startTime = CMTime(seconds: start, preferredTimescale: 600)
        player.seek(to: startTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak player] _ in
            DispatchQueue.main.async {
                guard let self, let player, self.player === player else { return }
                player.play()
                self.beginCountdown(fade: fade)
            }
        }
    }

    private func startFallback() {
        let colors: [NSColor] = [.systemRed, .black]
        var views: [NSView] = []
        for screen in NSScreen.screens {
            let window = OverlayWindow(frame: screen.frame)
            let view = bannerView(size: screen.frame.size, text: "NO TOUCHY", background: colors[0])
            window.contentView = view
            window.orderFrontRegardless()
            windows.append(window)
            views.append(view)
        }

        var tick = 0
        let beep = { NSSound(named: "Sosumi")?.play() }
        _ = beep()
        let timer = Timer(timeInterval: 0.45, repeats: true) { _ in
            tick += 1
            views.forEach { $0.layer?.backgroundColor = colors[tick % 2].cgColor }
            _ = beep()
        }
        RunLoop.main.add(timer, forMode: .common)
        flashTimer = timer
        beginCountdown(fade: 0)
    }
}
