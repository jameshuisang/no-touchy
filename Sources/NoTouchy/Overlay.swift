import AppKit

/// A borderless window above everything else that never takes focus or clicks,
/// so showing it doesn't change which app is in front.
final class OverlayWindow: NSWindow {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(frame, display: false)
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func fadeIn(duration: TimeInterval = 0.12) {
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = 1
        }
    }

    func fadeOut(duration: TimeInterval = 0.25) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            animator().alphaValue = 0
        }, completionHandler: { [self] in
            orderOut(nil)
        })
    }
}

func roundedFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    guard let descriptor = base.fontDescriptor.withDesign(.rounded),
          let rounded = NSFont(descriptor: descriptor, size: size) else { return base }
    return rounded
}

/// A full-screen view with one big centred line of text.
func bannerView(size: NSSize, text: String, background: NSColor) -> NSView {
    let view = NSView(frame: NSRect(origin: .zero, size: size))
    view.wantsLayer = true
    view.layer?.backgroundColor = background.cgColor

    let label = NSTextField(labelWithString: text)
    label.font = roundedFont(size: max(56, size.width / 9), weight: .black)
    label.textColor = .white
    label.alignment = .center
    label.maximumNumberOfLines = 2
    label.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(label)
    NSLayoutConstraint.activate([
        label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -80),
    ])
    return view
}

/// The first-offence warning, shown on every screen.
final class WarningOverlay {
    private var windows: [OverlayWindow] = []
    private var hideTimer: Timer?

    func show(text: String, for duration: TimeInterval = 4) {
        hide(animated: false)
        for screen in NSScreen.screens {
            let window = OverlayWindow(frame: screen.frame)
            window.contentView = bannerView(size: screen.frame.size,
                                            text: text,
                                            background: NSColor.black.withAlphaComponent(0.78))
            window.fadeIn()
            windows.append(window)
        }
        let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in
            self?.hide(animated: true)
        }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    func hide(animated: Bool) {
        hideTimer?.invalidate()
        hideTimer = nil
        for window in windows {
            if animated { window.fadeOut() } else { window.orderOut(nil) }
        }
        windows.removeAll()
    }
}

/// A dark pill under the menu bar with one line in it: a headline and, optionally,
/// a quieter follow-on that can show keys as keycaps.
final class Toast {
    /// A piece of the follow-on: plain words, or keys drawn as caps.
    enum Piece {
        case text(String)
        case keys([String])
    }

    private var window: OverlayWindow?
    private var hideTimer: Timer?

    /// `duration` defaults to long enough to read the words at an easy pace.
    func show(_ text: String, then pieces: [Piece] = [], icon: NSImage? = nil, for duration: TimeInterval? = nil) {
        hideTimer?.invalidate()
        window?.orderOut(nil)
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let pill = Toast.makePill(text, then: pieces, icon: icon)
        let size = pill.frame.size
        let visible = screen.visibleFrame
        let frame = NSRect(x: (visible.midX - size.width / 2).rounded(), y: visible.maxY - size.height - 14,
                           width: size.width, height: size.height)

        let window = OverlayWindow(frame: frame)
        window.contentView = pill
        window.fadeIn()
        self.window = window

        var words = text.split(separator: " ").count
        for piece in pieces {
            switch piece {
            case .text(let string): words += string.split(separator: " ").count
            case .keys: words += 1
            }
        }
        let timer = Timer(timeInterval: duration ?? max(1.8, 1.2 + Double(words) * 0.28), repeats: false) { [weak window] _ in
            window?.fadeOut()
        }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    static func makePill(_ text: String, then pieces: [Piece], icon: NSImage?) -> NSView {
        let quiet = NSColor.white.withAlphaComponent(0.7)
        func label(_ string: String, color: NSColor, weight: NSFont.Weight) -> NSTextField {
            let label = NSTextField(labelWithString: string)
            label.font = roundedFont(size: 14, weight: weight)
            label.textColor = color
            return label
        }

        var parts: [NSView] = []
        if let icon {
            let view = NSImageView(image: icon)
            view.contentTintColor = .white
            parts.append(view)
        }
        parts.append(label(text, color: .white, weight: .semibold))
        if !pieces.isEmpty {
            parts.append(label("—", color: NSColor.white.withAlphaComponent(0.4), weight: .regular))
        }
        for piece in pieces {
            switch piece {
            case .text(let string):
                parts.append(label(string, color: quiet, weight: .medium))
            case .keys(let caps):
                let row = NSStackView(views: caps.map(Keycap.init))
                row.spacing = 3
                parts.append(row)
            }
        }

        let row = NSStackView(views: parts)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7
        if icon != nil, parts.count > 1 { row.setCustomSpacing(10, after: parts[0]) }
        row.edgeInsets = NSEdgeInsets(top: 10, left: icon == nil ? 20 : 15, bottom: 10, right: 20)

        let size = row.fittingSize
        let pill = NSView(frame: NSRect(origin: .zero, size: size))
        pill.wantsLayer = true
        pill.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.82).cgColor
        pill.layer?.cornerRadius = size.height / 2
        row.frame = pill.bounds
        row.autoresizingMask = [.width, .height]
        pill.addSubview(row)
        return pill
    }
}

/// One key, drawn as a small raised cap for use on a dark toast.
final class Keycap: NSView {
    private let line: CTLine
    /// The box the glyphs actually fill, measured from the start of the baseline.
    private let ink: CGRect

    init(_ key: String) {
        let text = NSAttributedString(string: key, attributes: [
            .font: roundedFont(size: 12.5, weight: .semibold), .foregroundColor: NSColor.white,
        ])
        line = CTLineCreateWithAttributedString(text)
        ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        super.init(frame: .zero)
        setContentHuggingPriority(.required, for: .horizontal)
        setAccessibilityLabel(key)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Square for a single character, wider for names like "Space" or "F12".
    /// Even dimensions, so the middle falls on a whole point.
    override var intrinsicContentSize: NSSize {
        let width = max(22, (ink.width + 13).rounded(.up))
        return NSSize(width: width + width.truncatingRemainder(dividingBy: 2), height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        let cap = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5.5, yRadius: 5.5)
        NSColor.white.withAlphaComponent(0.16).setFill()
        cap.fill()
        NSColor.white.withAlphaComponent(0.28).setStroke()
        cap.lineWidth = 1
        cap.stroke()

        // Centre the drawn shape of the glyphs, not their line box: a line box leaves
        // room for descenders and side bearings, which pushes a lone capital off-centre.
        guard let current = NSGraphicsContext.current else { return }
        let context = current.cgContext
        context.saveGState()
        // Core Text draws with y running upwards; turn a top-down context the right way up first.
        if current.isFlipped {
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
        }
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: bounds.midX - ink.midX, y: bounds.midY - ink.midY)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
