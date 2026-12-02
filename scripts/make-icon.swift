// Builds Resources/AppIcon.icns from the artwork in Resources/AppIcon.svg, set on
// the standard macOS rounded-square plate.
// Run from the project root: swift scripts/make-icon.swift
import AppKit

guard let artwork = NSImage(contentsOf: URL(fileURLWithPath: "Resources/AppIcon.svg")) else {
    print("Couldn't read Resources/AppIcon.svg")
    exit(1)
}
/// How much the artwork is enlarged inside the plate; its own margin is generous.
let zoom: CGFloat = 1.3

let fm = FileManager.default
let iconset = fm.temporaryDirectory.appendingPathComponent("NoTouchy-\(UUID().uuidString).iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high

    // The standard macOS icon shape: an 824pt rounded square inside a 1024pt canvas.
    let s = CGFloat(pixels) / 1024
    let plate = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let path = NSBezierPath(roundedRect: plate, xRadius: 185 * s, yRadius: 185 * s)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.shadowBlurRadius = 20 * s
    shadow.set()
    NSColor.white.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    path.addClip()
    let side = plate.width * zoom
    artwork.draw(in: NSRect(x: plate.midX - side / 2, y: plate.midY - side / 2, width: side, height: side))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
if CommandLine.arguments.contains("--preview") {
    try render(pixels: 512).write(to: URL(fileURLWithPath: CommandLine.arguments.last!))
}
try? fm.removeItem(at: iconset)
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
