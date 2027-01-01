// Draws the app icon. Run: swift scripts/make-icon.swift, which rewrites scripts/AppIcon.icns.
import AppKit

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let unit = CGFloat(pixels) / 1024
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * unit, y: y * unit) }

    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit), xRadius: 186 * unit, yRadius: 186 * unit)
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.42, blue: 0.36, alpha: 1), ending: NSColor(srgbRed: 0.87, green: 0.13, blue: 0.42, alpha: 1))!.draw(in: tile, angle: -60)

    NSColor.white.set()
    // A play triangle pointing down, landing on a tray.
    let play = NSBezierPath()
    play.move(to: point(330, 690)); play.line(to: point(694, 690)); play.line(to: point(512, 420)); play.close()
    play.lineJoinStyle = .round; play.lineWidth = 70 * unit; play.fill(); play.stroke()
    let tray = NSBezierPath()
    tray.move(to: point(330, 290)); tray.line(to: point(694, 290))
    tray.lineCapStyle = .round; tray.lineWidth = 70 * unit; tray.stroke()
    return bitmap.representation(using: .png, properties: [:])!
}

let set = URL.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let icns = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "AppIcon.icns")
try Process.run(URL(filePath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", icns.path]).waitUntilExit()
