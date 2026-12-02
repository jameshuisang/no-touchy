import AppKit

/// The menu bar glyph: the app icon's face (Resources/AppIcon.svg) as a one-colour
/// template image, using the same eye, smile and shake shapes. Solid while armed.
enum StatusIcon {
    static func image(armed: Bool) -> NSImage {
        let size = NSSize(width: 23, height: 18)
        // Flipped, so the shapes can keep the artwork's own top-down coordinates.
        let image = NSImage(size: size, flipped: true) { rect in
            // The face spans x 34...113 and y 36.5...104.5 in the artwork.
            let scale = (rect.height - 1.5) / 68
            let transform = NSAffineTransform()
            transform.translateX(by: rect.midX, yBy: rect.midY)
            transform.scale(by: scale)
            transform.translateX(by: -73.4, yBy: -70.5)
            transform.concat()
            draw(filled: armed)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = armed ? "NoTouchy, active" : "NoTouchy"
        return image
    }

    private static func draw(filled: Bool) {
        let context = NSGraphicsContext.current
        NSColor.black.set()

        // The head.
        if filled {
            NSBezierPath(ovalIn: NSRect(x: 39, y: 36.5, width: 68, height: 68)).fill()
            context?.compositingOperation = .destinationOut
        } else {
            let outline = NSBezierPath(ovalIn: NSRect(x: 42, y: 39.5, width: 62, height: 62))
            outline.lineWidth = 6
            outline.stroke()
        }

        // The shake strokes cross the edge of the head: clear a thin gap round them first.
        let shake = NSBezierPath()
        shakeStrokes.forEach { shake.append(path($0)) }
        shake.lineJoinStyle = .round
        context?.compositingOperation = .destinationOut
        shake.lineWidth = 4.5
        shake.stroke()

        // Closed eyes and smile: cut out of a solid head, drawn inside an outlined one.
        // A hairline stroke keeps them from thinning away at menu bar size.
        context?.compositingOperation = filled ? .destinationOut : .sourceOver
        let features = NSBezierPath()
        features.append(path(closedEye))
        let rightEye = path(closedEye)
        rightEye.transform(using: AffineTransform(translationByX: 25.35, byY: 0.02))
        features.append(rightEye)
        features.append(path(smile))
        features.lineWidth = 1.2
        features.lineJoinStyle = .round
        features.fill()
        features.stroke()

        context?.compositingOperation = .sourceOver
        shake.lineWidth = 0.8
        shake.fill()
        shake.stroke()
    }

    // MARK: Shapes, as path data from Resources/AppIcon.svg

    private static let closedEye = "M43.2 66.95C43.46 66.12 44.16 66.18 44.82 66.83C46.43 68.42 48.13 69.02 50.65 69.06C53.31 69.1 55.21 68.13 56.68 66.77C57.57 65.98 58.32 66.35 58.12 67.6C57.5 71.34 54.33 73.98 50.68 74.02C47.02 74.05 44.2 71.57 43.27 68.45C43.1 67.89 43.06 67.36 43.2 66.95Z"
    private static let smile = "M49.45 81.44C49.74 81.1 50.36 81.22 50.98 81.63C54.27 83.93 58.61 85.26 63.46 85.27C68.32 85.26 72.25 83.9 75.9 81.61C76.7 81.12 77.24 81.15 77.36 81.64C77.54 82.33 76.32 83.71 75.31 84.61C71.91 87.83 67.86 89.49 63.41 89.49C58.39 89.49 53.96 87.39 50.67 83.58C49.91 82.72 49.09 81.9 49.45 81.44Z"
    private static let shakeStrokes = [
        "M39.7 74.69C38.33 75.81 36.97 76.55 37.39 77.36C37.96 78.48 42.74 79.29 48.19 80.95C44.3 82.08 39.13 81.27 35.69 79.29C34.28 78.5 33.62 77.74 34.31 76.68C35.18 75.33 37.71 74.73 39.7 74.69Z",
        "M96.24 73.47C96.76 72.04 99.41 71.6 102.27 71.16C106.18 70.58 109.03 69.23 112.67 67.96C110.99 70.7 107.08 73.16 103.27 73.87C100.53 74.38 97.47 74.55 96.24 73.47Z",
        "M92.77 79.02C93.05 77.32 96.71 76.67 100.16 76.11C104.47 75.42 107.47 74.16 110.69 72.98C108.98 75.86 105.11 78.19 100.72 78.99C97.65 79.54 94.91 80.09 92.77 79.75Z",
    ]

    /// Reads the subset of SVG path data the artwork uses: absolute M, C and Z.
    private static func path(_ data: String) -> NSBezierPath {
        let path = NSBezierPath()
        let scanner = Scanner(string: data)
        scanner.charactersToBeSkipped = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ","))
        func point() -> NSPoint? {
            guard let x = scanner.scanDouble(), let y = scanner.scanDouble() else { return nil }
            return NSPoint(x: x, y: y)
        }
        while let command = scanner.scanCharacter() {
            switch command {
            case "M":
                if let start = point() { path.move(to: start) }
            case "C":
                // One C can carry several curves in a row.
                while let first = point(), let second = point(), let end = point() {
                    path.curve(to: end, controlPoint1: first, controlPoint2: second)
                }
            case "Z":
                path.close()
            default:
                break
            }
        }
        return path
    }
}
