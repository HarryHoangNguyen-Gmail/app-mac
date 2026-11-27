import AppKit

let outputDir = CommandLine.arguments.dropFirst().first ?? "."
let dir = URL(fileURLWithPath: outputDir, isDirectory: true)

func drawIcon(side: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: side, height: side))
    image.lockFocus()
    defer { image.unlockFocus() }
    guard let ctx = NSGraphicsContext.current?.cgContext else { return image }

    let rect = CGRect(x: 0, y: 0, width: side, height: side)
    let bg = NSBezierPath(roundedRect: rect, xRadius: side * 0.223, yRadius: side * 0.223)
    bg.addClip()

    let colors = [
        NSColor(srgbRed: 0.16, green: 0.48, blue: 0.98, alpha: 1).cgColor,
        NSColor(srgbRed: 0.05, green: 0.22, blue: 0.62, alpha: 1).cgColor,
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: side * 0.2, y: side),
            end: CGPoint(x: side * 0.85, y: 0),
            options: []
        )
    }

    NSGraphicsContext.current?.cgContext.resetClip()
    let inset = side * 0.27
    let finder = rect.insetBy(dx: inset, dy: inset)
    let stroke = max(1, side * 0.055)
    let finderPath = NSBezierPath(
        roundedRect: finder.insetBy(dx: stroke / 2, dy: stroke / 2),
        xRadius: side * 0.08,
        yRadius: side * 0.08
    )
    finderPath.lineWidth = stroke
    NSColor.white.setStroke()
    finderPath.stroke()

    let arm = stroke
    let corner = side * 0.11
    func tick(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
        let path = NSBezierPath()
        path.move(to: CGPoint(x: x, y: y + dy * corner))
        path.line(to: CGPoint(x: x, y: y))
        path.line(to: CGPoint(x: x + dx * corner, y: y))
        path.lineWidth = arm
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
    NSColor.white.setStroke()
    tick(finder.minX, finder.minY, 1, 1)
    tick(finder.maxX, finder.minY, -1, 1)
    tick(finder.minX, finder.maxY, 1, -1)
    tick(finder.maxX, finder.maxY, -1, -1)

    let dot = side * 0.075
    let dotRect = CGRect(x: finder.midX - dot, y: finder.midY - dot, width: dot * 2, height: dot * 2)
    NSColor(srgbRed: 1, green: 0.82, blue: 0.28, alpha: 1).setFill()
    NSBezierPath(ovalIn: dotRect).fill()
    return image
}

func writePNG(_ image: NSImage, name: String) {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        fputs("Không xuất được \(name)\n", stderr)
        exit(1)
    }
    let url = dir.appendingPathComponent(name)
    do {
        try png.write(to: url)
    } catch {
        fputs("\(error)\n", stderr)
        exit(1)
    }
}

let files: [(CGFloat, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for (side, name) in files {
    writePNG(drawIcon(side: side), name: name)
}
