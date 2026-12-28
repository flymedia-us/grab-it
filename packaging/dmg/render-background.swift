#!/usr/bin/env swift
import AppKit

/// Renders the drag-and-drop DMG window background at 1x and 2x.
///
/// Layout is in window points (660×400). Icon positions in
/// `packaging/dmg/settings.py` must stay aligned with the chevron drawn here:
/// Grab It.app at (168, 190), Applications at (492, 190).

let windowSize = NSSize(width: 660, height: 400)

func drawBackground() {
    let bounds = NSRect(origin: .zero, size: windowSize)

    // Deep slate base with subtle navy/indigo/teal radial glows echoing Grab It's app icon.
    let baseGradient = NSGradient(
        starting: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.17, alpha: 1),
        ending: NSColor(calibratedRed: 0.06, green: 0.12, blue: 0.16, alpha: 1)
    )
    baseGradient?.draw(in: bounds, angle: -25)

    let topLeftGlow = NSGradient(
        starting: NSColor(calibratedRed: 0.28, green: 0.36, blue: 0.85, alpha: 0.22),
        ending: NSColor(calibratedRed: 0.28, green: 0.36, blue: 0.85, alpha: 0.0)
    )
    topLeftGlow?.draw(
        fromCenter: NSPoint(x: 90, y: 340),
        radius: 0,
        toCenter: NSPoint(x: 90, y: 340),
        radius: 260,
        options: []
    )

    let bottomRightGlow = NSGradient(
        starting: NSColor(calibratedRed: 0.06, green: 0.56, blue: 0.68, alpha: 0.22),
        ending: NSColor(calibratedRed: 0.06, green: 0.56, blue: 0.68, alpha: 0.0)
    )
    bottomRightGlow?.draw(
        fromCenter: NSPoint(x: 570, y: 55),
        radius: 0,
        toCenter: NSPoint(x: 570, y: 55),
        radius: 260,
        options: []
    )

    let title = "Grab It" as NSString
    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 28, weight: .semibold),
        .foregroundColor: NSColor(calibratedWhite: 0.96, alpha: 1),
    ]
    let titleSize = title.size(withAttributes: titleAttrs)
    // Unflipped AppKit coordinates: y=0 is the bottom of the window.
    title.draw(
        at: NSPoint(x: (windowSize.width - titleSize.width) / 2, y: 350),
        withAttributes: titleAttrs
    )

    let subtitle = "Drag to Applications" as NSString
    let subtitleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13, weight: .medium),
        .foregroundColor: NSColor(calibratedWhite: 0.68, alpha: 1),
    ]
    let subtitleSize = subtitle.size(withAttributes: subtitleAttrs)
    subtitle.draw(
        at: NSPoint(x: (windowSize.width - subtitleSize.width) / 2, y: 326),
        withAttributes: subtitleAttrs
    )

    // 190pt from the top matches icon_locations in packaging/dmg/settings.py.
    drawChevron(center: NSPoint(x: 330, y: windowSize.height - 190))
}

func drawChevron(center: NSPoint) {
    let path = NSBezierPath()
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.lineWidth = 8
    path.move(to: NSPoint(x: center.x - 14, y: center.y + 22))
    path.line(to: NSPoint(x: center.x + 16, y: center.y))
    path.line(to: NSPoint(x: center.x - 14, y: center.y - 22))
    NSColor(calibratedWhite: 1, alpha: 0.40).setStroke()
    path.stroke()
}

func writePNG(scale: CGFloat, url: URL) throws {
    let pixelWidth = Int(windowSize.width * scale)
    let pixelHeight = Int(windowSize.height * scale)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelWidth,
        pixelsHigh: pixelHeight,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fputs("error: could not create bitmap\n", stderr)
        exit(1)
    }
    rep.size = windowSize
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    drawBackground()
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("error: could not encode PNG\n", stderr)
        exit(1)
    }
    try data.write(to: url, options: .atomic)
}

let here = URL(fileURLWithPath: CommandLine.arguments[0])
    .resolvingSymlinksInPath()
    .deletingLastPathComponent()
try writePNG(scale: 1, url: here.appendingPathComponent("background.png"))
try writePNG(scale: 2, url: here.appendingPathComponent("background@2x.png"))

let twoX = here.appendingPathComponent("background@2x.png").path
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
proc.arguments = [
    "-s", "dpiWidth", "144",
    "-s", "dpiHeight", "144",
    twoX,
]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    fputs("warning: sips failed to set 144 dpi on background@2x.png\n", stderr)
}

print("wrote \(here.path)/background.png")
print("wrote \(here.path)/background@2x.png")
