import AppKit

enum AnnotateTool: Int, CaseIterable {
    case pen
    case highlighter
    case line
    case arrow
    case rectangle
    case ellipse
    case text

    var symbol: String {
        switch self {
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "character.cursor.ibeam"
        }
    }

    var title: String {
        switch self {
        case .pen: return "Bút"
        case .highlighter: return "Dạ quang"
        case .line: return "Đường"
        case .arrow: return "Mũi tên"
        case .rectangle: return "Chữ nhật"
        case .ellipse: return "Elip"
        case .text: return "Chữ"
        }
    }

    var shortcut: String {
        switch self {
        case .pen: return "P"
        case .highlighter: return "H"
        case .line: return "L"
        case .arrow: return "A"
        case .rectangle: return "R"
        case .ellipse: return "O"
        case .text: return "T"
        }
    }
}

struct Stroke {
    var tool: AnnotateTool
    var points: [CGPoint]
    var color: NSColor
    var width: CGFloat
    var text: String = ""
    var fontSize: CGFloat = 20
    var textBox: CGRect = .zero
}

enum Palette {
    static let colors: [NSColor] = [
        NSColor(srgbRed: 0.95, green: 0.23, blue: 0.24, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.55, blue: 0.10, alpha: 1),
        NSColor(srgbRed: 0.98, green: 0.82, blue: 0.18, alpha: 1),
        NSColor(srgbRed: 0.18, green: 0.78, blue: 0.38, alpha: 1),
        NSColor(srgbRed: 0.20, green: 0.48, blue: 0.98, alpha: 1),
        NSColor(srgbRed: 0.62, green: 0.34, blue: 0.98, alpha: 1),
        .white,
        .black,
    ]
}

enum AnnotationDraw {
    static func draw(strokes: [Stroke], live: Stroke?) {
        for stroke in strokes { draw(stroke) }
        if let live { draw(live) }
    }

    static func draw(_ stroke: Stroke) {
        switch stroke.tool {
        case .pen, .highlighter:
            drawFreehand(stroke)
        case .line:
            drawLine(stroke)
        case .arrow:
            drawArrow(stroke)
        case .rectangle, .ellipse:
            drawShape(stroke)
        case .text:
            drawText(stroke)
        }
    }

    private static func drawFreehand(_ stroke: Stroke) {
        let color = stroke.tool == .highlighter
            ? stroke.color.withAlphaComponent(0.38)
            : stroke.color
        let width = stroke.tool == .highlighter ? max(18, stroke.width * 6) : max(1, stroke.width)
        guard let first = stroke.points.first else { return }
        if stroke.points.count == 1 {
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width)).fill()
            return
        }
        let path = NSBezierPath()
        path.move(to: first)
        for point in stroke.points.dropFirst() { path.line(to: point) }
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }

    private static func drawLine(_ stroke: Stroke) {
        guard stroke.points.count >= 2 else { return }
        let path = NSBezierPath()
        path.move(to: stroke.points[0])
        path.line(to: stroke.points[1])
        path.lineWidth = max(1, stroke.width)
        path.lineCapStyle = .round
        stroke.color.setStroke()
        path.stroke()
    }

    private static func drawArrow(_ stroke: Stroke) {
        guard stroke.points.count >= 2 else { return }
        let start = stroke.points[0]
        let end = stroke.points[1]
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }
        let angle = atan2(dy, dx)
        let head = max(stroke.width * 4.2, 16)
        let wing = CGFloat.pi / 7
        let lineEnd = CGPoint(
            x: end.x - cos(angle) * head * 0.72,
            y: end.y - sin(angle) * head * 0.72
        )
        let line = NSBezierPath()
        line.move(to: start)
        line.line(to: lineEnd)
        line.lineWidth = max(1, stroke.width)
        line.lineCapStyle = .round
        stroke.color.setStroke()
        line.stroke()

        let headPath = NSBezierPath()
        headPath.move(to: end)
        headPath.line(to: CGPoint(x: end.x - head * cos(angle - wing), y: end.y - head * sin(angle - wing)))
        headPath.line(to: CGPoint(x: end.x - head * cos(angle + wing), y: end.y - head * sin(angle + wing)))
        headPath.close()
        stroke.color.setFill()
        headPath.fill()
    }

    private static func drawShape(_ stroke: Stroke) {
        guard stroke.points.count >= 2 else { return }
        let a = stroke.points[0]
        let b = stroke.points[1]
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        guard rect.width > 0.5 || rect.height > 0.5 else { return }
        let path = stroke.tool == .ellipse ? NSBezierPath(ovalIn: rect) : NSBezierPath(rect: rect)
        path.lineWidth = max(1, stroke.width)
        path.lineJoinStyle = .miter
        stroke.color.setStroke()
        path.stroke()
    }

    private static func drawText(_ stroke: Stroke) {
        guard !stroke.text.isEmpty, stroke.textBox.width > 2 else { return }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        let string = NSAttributedString(
            string: stroke.text,
            attributes: [
                .font: NSFont.systemFont(ofSize: stroke.fontSize, weight: .semibold),
                .foregroundColor: stroke.color,
                .paragraphStyle: style,
            ]
        )
        string.draw(with: stroke.textBox, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }
}

enum AnnotationRenderer {
    static func render(base: CGImage, strokes: [Stroke]) -> CGImage? {
        let width = base.width
        let height = base.height
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        let saved = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        AnnotationDraw.draw(strokes: strokes, live: nil)
        NSGraphicsContext.current = saved
        return ctx.makeImage()
    }
}

enum Clipboard {
    static func write(image: CGImage, logicalSize: CGSize) {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = logicalSize
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        let nsImage = NSImage(size: logicalSize)
        nsImage.addRepresentation(rep)
        let tiff = nsImage.tiffRepresentation
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        var types: [NSPasteboard.PasteboardType] = [.png]
        if tiff != nil { types.append(.tiff) }
        pasteboard.addTypes(types, owner: nil)
        pasteboard.setData(png, forType: .png)
        if let tiff {
            pasteboard.setData(tiff, forType: .tiff)
        }
    }
}

enum AnnotationSelfTest {
    static func run() -> Bool {
        let width = 240
        let height = 140
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let base = ctx.makeImage() else {
            fputs("SELFTEST_FAIL image\n", stderr)
            return false
        }
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let white = ctx.makeImage() else { return false }
        let stroke = Stroke(
            tool: .rectangle,
            points: [CGPoint(x: 20, y: 30), CGPoint(x: 120, y: 90)],
            color: .systemRed,
            width: 8
        )
        guard let rendered = AnnotationRenderer.render(base: white, strokes: [stroke]) else {
            fputs("SELFTEST_FAIL render\n", stderr)
            return false
        }
        let rep = NSBitmapImageRep(cgImage: rendered)
        var red = 0
        var light = 0
        for y in stride(from: 0, to: height, by: 2) {
            for x in stride(from: 0, to: width, by: 2) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent > 0.7 && color.greenComponent < 0.35 { red += 1 }
                if color.redComponent > 0.9 && color.greenComponent > 0.9 && color.blueComponent > 0.9 { light += 1 }
            }
        }
        let cocoa = CGRect(x: 12, y: 40, width: 80, height: 30)
        let roundTrip = DisplaySpace.toCocoa(DisplaySpace.fromCocoa(cocoa))
        let geometryOK = abs(roundTrip.minX - cocoa.minX) < 0.01 && abs(roundTrip.minY - cocoa.minY) < 0.01
        guard HotkeyConfig.default.displayString == "⌃⌥S" else {
            fputs("SELFTEST_FAIL hotkey \(HotkeyConfig.default.displayString)\n", stderr)
            return false
        }
        guard red > 4, light > 20, geometryOK, base.width == width else {
            fputs("SELFTEST_FAIL red=\(red) light=\(light) geometry=\(geometryOK)\n", stderr)
            return false
        }
        guard viewDrawsScaledStroke() else { return false }
        let control = CGEventFlags.maskControl
        guard CtrlKeyRewrite.shouldRewrite(keyCode: CtrlKeyRewrite.keyC, flags: control, skipApp: false),
              CtrlKeyRewrite.shouldRewrite(keyCode: CtrlKeyRewrite.keyV, flags: control, skipApp: false),
              !CtrlKeyRewrite.shouldRewrite(keyCode: CtrlKeyRewrite.keyC, flags: control.union(.maskShift), skipApp: false),
              !CtrlKeyRewrite.shouldRewrite(keyCode: CtrlKeyRewrite.keyC, flags: control, skipApp: true)
        else {
            fputs("SELFTEST_FAIL ctrl rewrite\n", stderr)
            return false
        }
        let rewritten = CtrlKeyRewrite.commandFlags(replacing: control)
        guard rewritten.contains(.maskCommand), !rewritten.contains(.maskControl) else {
            fputs("SELFTEST_FAIL ctrl flags\n", stderr)
            return false
        }
        fputs("SELFTEST_OK\n", stderr)
        return true
    }

    private static func viewDrawsScaledStroke() -> Bool {
        let imageWidth = 200
        let imageHeight = 100
        guard let ctx = CGContext(
            data: nil,
            width: imageWidth,
            height: imageHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
        guard let image = ctx.makeImage() else { return false }
        let view = CanvasView(image: image)
        view.frame = NSRect(x: 0, y: 0, width: 100, height: 50)
        view.previewStrokes = [
            Stroke(
                tool: .line,
                points: [CGPoint(x: 8, y: 90), CGPoint(x: 190, y: 90)],
                color: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1),
                width: 8
            )
        ]
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 100,
            pixelsHigh: 50,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        view.draw(view.bounds)
        NSGraphicsContext.restoreGraphicsState()
        var red = 0
        for y in 0..<50 {
            for x in stride(from: 0, to: 100, by: 2) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent > 0.7 && color.greenComponent < 0.3 { red += 1 }
            }
        }
        guard red > 4 else {
            fputs("SELFTEST_FAIL view-draw red=\(red)\n", stderr)
            return false
        }
        return true
    }
}

@MainActor
final class AnnotationEditor: NSObject, NSTextFieldDelegate {
    var onCopied: (() -> Void)?
    var onCancel: (() -> Void)?

    private let shot: Shot
    private let screen: NSScreen
    private let window: NSWindow
    private let chrome = NSView()
    private let material = NSVisualEffectView()
    private let canvas: CanvasView
    private var toolButtons: [ToolButton] = []
    private var colorButtons: [ColorDot] = []
    private let widthSlider = NSSlider(value: 4, minValue: 1, maxValue: 16, target: nil, action: nil)
    private let widthPreview = WidthPreview()
    private let undoButton = NSButton()
    private let redoButton = NSButton()
    private var monitor: Any?
    private var closed = false

    private var tool: AnnotateTool = .pen
    private var colorIndex = 0
    private var strokes: [Stroke] = []
    private var redoStack: [Stroke] = []
    private var textField: NSTextField?

    init(shot: Shot, screen: NSScreen) {
        self.shot = shot
        self.screen = screen
        canvas = CanvasView(image: shot.image)
        window = EditorWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        super.init()
        loadPreferences()
        widthSlider.target = self
        widthSlider.action = #selector(widthChanged)
        canvas.host = self
        build()
        layoutWindow()
    }

    private var shown = false

    func show() {
        if !shown {
            shown = true
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKey(event)
            }
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.alphaValue = 1
        window.orderFrontRegardless()
        window.makeKey()
        window.makeFirstResponder(canvas)
    }

    func closeWithoutCopy() {
        finish(copied: false)
    }

    fileprivate var currentTool: AnnotateTool { tool }
    fileprivate var currentColor: NSColor { Palette.colors[colorIndex] }
    fileprivate var currentWidth: CGFloat { widthSlider.doubleValue }

    fileprivate func beginStroke(at point: CGPoint) {
        commitTextField()
        canvas.live = Stroke(tool: tool, points: [point], color: currentColor, width: currentWidth)
        canvas.needsDisplay = true
    }

    fileprivate func extendStroke(to point: CGPoint, shift: Bool) {
        guard var live = canvas.live, let start = live.points.first else { return }
        let next = constrained(point, from: start, shift: shift, tool: live.tool)
        switch live.tool {
        case .pen, .highlighter:
            if shift {
                live.points = [start, next]
            } else if let last = live.points.last, hypot(last.x - next.x, last.y - next.y) >= 1 {
                live.points.append(next)
            }
        default:
            live.points = [start, next]
        }
        canvas.live = live
        canvas.needsDisplay = true
    }

    fileprivate func endStroke() {
        guard let live = canvas.live else { return }
        canvas.live = nil
        let keep: Bool
        switch live.tool {
        case .pen, .highlighter:
            keep = !live.points.isEmpty
        default:
            guard live.points.count >= 2 else {
                canvas.needsDisplay = true
                return
            }
            let a = live.points[0]
            let b = live.points[1]
            keep = hypot(a.x - b.x, a.y - b.y) >= 2
        }
        if keep {
            strokes.append(live)
            redoStack.removeAll()
        }
        refreshHistoryButtons()
        canvas.needsDisplay = true
    }

    fileprivate func placeText(at viewPoint: CGPoint) {
        commitTextField()
        let width = min(360, max(80, canvas.bounds.width - viewPoint.x - 8))
        let height: CGFloat = 36
        let field = NSTextField(frame: NSRect(x: viewPoint.x, y: viewPoint.y - height / 2, width: width, height: height))
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = true
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 20, weight: .semibold)
        field.textColor = currentColor
        field.backgroundColor = textBackdrop(for: currentColor)
        field.delegate = self
        field.placeholderString = "Nhập chữ…"
        if let cell = field.cell as? NSTextFieldCell {
            cell.wraps = true
            cell.isScrollable = false
            cell.lineBreakMode = .byWordWrapping
        }
        canvas.addSubview(field)
        textField = field
        window.makeFirstResponder(field)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitTextField()
    }

    private func commitTextField() {
        guard let field = textField else { return }
        textField = nil
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let frame = field.frame
        field.removeFromSuperview()
        guard !text.isEmpty, canvas.bounds.width > 1, canvas.bounds.height > 1 else { return }
        let scaleX = CGFloat(shot.image.width) / canvas.bounds.width
        let scaleY = CGFloat(shot.image.height) / canvas.bounds.height
        let box = CGRect(
            x: frame.minX * scaleX,
            y: frame.minY * scaleY,
            width: frame.width * scaleX,
            height: frame.height * scaleY
        )
        strokes.append(Stroke(
            tool: .text,
            points: [],
            color: field.textColor ?? currentColor,
            width: currentWidth,
            text: text,
            fontSize: 20 * scaleY,
            textBox: box
        ))
        redoStack.removeAll()
        refreshHistoryButtons()
        canvas.needsDisplay = true
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard event.window === window else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let editing = window.firstResponder is NSText
        if event.keyCode == 53 {
            cancel()
            return nil
        }
        if flags.contains(.command), chars == "c", !editing {
            copyImage()
            return nil
        }
        if flags.contains(.command), chars == "z", !editing {
            if flags.contains(.shift) { redo() } else { undo() }
            return nil
        }
        if (event.keyCode == 36 || event.keyCode == 76), !editing {
            copyImage()
            return nil
        }
        if !editing, !flags.contains(.command), !flags.contains(.option), !flags.contains(.control) {
            switch chars {
            case "p": setTool(.pen)
            case "h": setTool(.highlighter)
            case "l": setTool(.line)
            case "a": setTool(.arrow)
            case "r": setTool(.rectangle)
            case "o": setTool(.ellipse)
            case "t": setTool(.text)
            default: return event
            }
            return nil
        }
        return event
    }

    private func setTool(_ next: AnnotateTool) {
        tool = next
        UserDefaults.standard.set(next.rawValue, forKey: "markshot.tool")
        for button in toolButtons { button.isChosen = button.tool == next }
        window.invalidateCursorRects(for: canvas)
        if next != .text { commitTextField() }
    }

    private func setColor(_ index: Int) {
        colorIndex = index
        UserDefaults.standard.set(index, forKey: "markshot.color")
        for button in colorButtons { button.isChosen = button.index == index }
        widthPreview.color = currentColor
        widthPreview.needsDisplay = true
        textField?.textColor = currentColor
        textField?.backgroundColor = textBackdrop(for: currentColor)
    }

    @objc private func widthChanged() {
        UserDefaults.standard.set(widthSlider.doubleValue, forKey: "markshot.width")
        widthPreview.lineWidth = currentWidth
        widthPreview.needsDisplay = true
    }

    @objc private func undo() {
        guard !strokes.isEmpty else { return }
        redoStack.append(strokes.removeLast())
        refreshHistoryButtons()
        canvas.needsDisplay = true
    }

    @objc private func redo() {
        guard let stroke = redoStack.popLast() else { return }
        strokes.append(stroke)
        refreshHistoryButtons()
        canvas.needsDisplay = true
    }

    @objc private func copyImage() {
        commitTextField()
        guard let image = AnnotationRenderer.render(base: shot.image, strokes: strokes) else { return }
        Clipboard.write(image: image, logicalSize: shot.logicalSize)
        finish(copied: true)
    }

    @objc private func cancel() {
        textField?.removeFromSuperview()
        textField = nil
        finish(copied: false)
    }

    private func finish(copied: Bool) {
        guard !closed else { return }
        closed = true
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        window.orderOut(nil)
        window.contentView = nil
        NSApp.setActivationPolicy(.accessory)
        if copied { onCopied?() } else { onCancel?() }
        onCopied = nil
        onCancel = nil
    }

    private func refreshHistoryButtons() {
        undoButton.isEnabled = !strokes.isEmpty
        redoButton.isEnabled = !redoStack.isEmpty
    }

    private func loadPreferences() {
        let defaults = UserDefaults.standard
        if let stored = AnnotateTool(rawValue: defaults.integer(forKey: "markshot.tool")),
           defaults.object(forKey: "markshot.tool") != nil {
            tool = stored
        }
        if defaults.object(forKey: "markshot.color") != nil {
            let index = defaults.integer(forKey: "markshot.color")
            if Palette.colors.indices.contains(index) { colorIndex = index }
        }
        if defaults.object(forKey: "markshot.width") != nil {
            widthSlider.doubleValue = min(16, max(1, defaults.double(forKey: "markshot.width")))
        }
    }

    private func constrained(_ point: CGPoint, from start: CGPoint, shift: Bool, tool: AnnotateTool) -> CGPoint {
        guard shift else { return point }
        let dx = point.x - start.x
        let dy = point.y - start.y
        switch tool {
        case .rectangle, .ellipse:
            let side = max(abs(dx), abs(dy))
            let sx: CGFloat = dx < 0 ? -1 : 1
            let sy: CGFloat = dy < 0 ? -1 : 1
            return CGPoint(x: start.x + side * sx, y: start.y + side * sy)
        default:
            if abs(dx) >= abs(dy) { return CGPoint(x: point.x, y: start.y) }
            return CGPoint(x: start.x, y: point.y)
        }
    }

    private func textBackdrop(for color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        return luminance < 0.45
            ? NSColor.white.withAlphaComponent(0.88)
            : NSColor.black.withAlphaComponent(0.55)
    }

    private func build() {
        window.level = .popUpMenu
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.title = "Chú thích ảnh"
        window.appearance = NSAppearance(named: .vibrantDark)

        chrome.wantsLayer = true
        chrome.layer?.masksToBounds = false
        chrome.layer?.shadowColor = NSColor.black.cgColor
        chrome.layer?.shadowOpacity = 0
        chrome.layer?.shadowRadius = 28
        chrome.layer?.shadowOffset = CGSize(width: 0, height: -10)

        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 16
        material.layer?.masksToBounds = true
        material.layer?.borderWidth = 1
        material.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor

        let row1 = NSStackView()
        row1.orientation = .horizontal
        row1.alignment = .centerY
        row1.spacing = 4
        for item in AnnotateTool.allCases {
            let button = ToolButton(tool: item)
            button.target = self
            button.action = #selector(toolClicked(_:))
            button.isChosen = item == tool
            toolButtons.append(button)
            row1.addArrangedSubview(button)
        }
        row1.addArrangedSubview(separator())
        for (index, color) in Palette.colors.enumerated() {
            let dot = ColorDot(index: index, color: color)
            dot.target = self
            dot.action = #selector(colorClicked(_:))
            dot.isChosen = index == colorIndex
            colorButtons.append(dot)
            row1.addArrangedSubview(dot)
        }
        row1.addArrangedSubview(separator())
        widthSlider.controlSize = .small
        widthSlider.translatesAutoresizingMaskIntoConstraints = false
        widthSlider.widthAnchor.constraint(equalToConstant: 96).isActive = true
        widthPreview.color = currentColor
        widthPreview.lineWidth = currentWidth
        widthPreview.translatesAutoresizingMaskIntoConstraints = false
        widthPreview.widthAnchor.constraint(equalToConstant: 18).isActive = true
        widthPreview.heightAnchor.constraint(equalToConstant: 18).isActive = true
        row1.addArrangedSubview(widthSlider)
        row1.addArrangedSubview(widthPreview)

        let row2 = NSStackView()
        row2.orientation = .horizontal
        row2.alignment = .centerY
        row2.spacing = 6
        configureHistory(undoButton, symbol: "arrow.uturn.backward", tip: "Hoàn tác (⌘Z)", action: #selector(undo))
        configureHistory(redoButton, symbol: "arrow.uturn.forward", tip: "Làm lại (⇧⌘Z)", action: #selector(redo))
        row2.addArrangedSubview(undoButton)
        row2.addArrangedSubview(redoButton)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        row2.addArrangedSubview(spacer)
        let cancelButton = NSButton(title: "Hủy", target: self, action: #selector(cancel))
        cancelButton.bezelStyle = .rounded
        cancelButton.toolTip = "Bỏ ảnh chụp (Esc)"
        let copyButton = NSButton(title: "Chép ảnh", target: self, action: #selector(copyImage))
        copyButton.bezelStyle = .rounded
        copyButton.bezelColor = .controlAccentColor
        copyButton.contentTintColor = .white
        copyButton.toolTip = "Chép vào clipboard (⌘C hoặc Enter)"
        if let image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Chép ảnh") {
            copyButton.image = image
            copyButton.imagePosition = .imageLeading
            copyButton.imageHugsTitle = true
        }
        row2.addArrangedSubview(cancelButton)
        row2.addArrangedSubview(copyButton)

        material.addSubview(row1)
        material.addSubview(row2)
        material.addSubview(canvas)
        chrome.addSubview(material)
        window.contentView = chrome
        self.row1 = row1
        self.row2 = row2
        refreshHistoryButtons()
    }

    private var row1: NSStackView?
    private var row2: NSStackView?

    private func layoutWindow() {
        guard let row1, let row2 else { return }
        let pad: CGFloat = 14
        let gap: CGFloat = 10
        row1.layoutSubtreeIfNeeded()
        row2.layoutSubtreeIfNeeded()
        var toolsSize = row1.fittingSize
        var actionsSize = row2.fittingSize
        if toolsSize.width < 80 { toolsSize.width = 620 }
        if toolsSize.height < 24 { toolsSize.height = 32 }
        if actionsSize.width < 80 { actionsSize.width = 280 }
        if actionsSize.height < 20 { actionsSize.height = 28 }
        let visible = screen.visibleFrame
        let maxW = visible.width - 36
        let maxH = visible.height - 36
        let actionHeight = max(actionsSize.height, 28)
        let chromeH = toolsSize.height + actionHeight + gap + pad * 2 + 12
        var canvasW = max(shot.logicalSize.width, 1)
        var canvasH = max(shot.logicalSize.height, 1)
        let shortest = min(canvasW, canvasH)
        if shortest < 280 {
            let boost = min(4, 280 / shortest)
            canvasW *= boost
            canvasH *= boost
        }
        let fit = min(1, (maxW - pad * 2) / canvasW, (maxH - chromeH) / canvasH)
        canvasW = max(1, (canvasW * fit).rounded())
        canvasH = max(1, (canvasH * fit).rounded())
        let contentW = min(maxW, max(canvasW, toolsSize.width, actionsSize.width) + pad * 2)
        let contentH = min(maxH, canvasH + chromeH)
        let origin = NSPoint(
            x: visible.midX - contentW / 2,
            y: visible.midY - contentH / 2
        )
        window.setFrame(NSRect(x: origin.x, y: origin.y, width: contentW, height: contentH), display: false)
        chrome.frame = NSRect(x: 0, y: 0, width: contentW, height: contentH)
        material.frame = chrome.bounds
        chrome.layer?.shadowPath = CGPath(
            roundedRect: chrome.bounds,
            cornerWidth: 16,
            cornerHeight: 16,
            transform: nil
        )
        row1.frame = NSRect(x: pad, y: contentH - pad - toolsSize.height, width: toolsSize.width, height: toolsSize.height)
        row2.frame = NSRect(
            x: pad,
            y: row1.frame.minY - gap - actionHeight,
            width: contentW - pad * 2,
            height: actionHeight
        )
        canvas.frame = NSRect(
            x: (contentW - canvasW) / 2,
            y: pad,
            width: canvasW,
            height: canvasH
        )
        row2.layoutSubtreeIfNeeded()
        if ProcessInfo.processInfo.environment["MARKSHOT_DEBUG"] == "1" {
            fputs(
                "layout window=\(window.frame.debugDescription) canvas=\(canvas.frame.debugDescription) tools=\(row1.frame.debugDescription) actions=\(row2.frame.debugDescription)\n",
                stderr
            )
        }
    }

    private func separator() -> NSView {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 1).isActive = true
        box.heightAnchor.constraint(equalToConstant: 16).isActive = true
        return box
    }

    private func configureHistory(_ button: NSButton, symbol: String, tip: String, action: Selector) {
        button.bezelStyle = .rounded
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        button.imagePosition = .imageOnly
        button.toolTip = tip
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 36).isActive = true
    }

    @objc private func toolClicked(_ sender: ToolButton) {
        setTool(sender.tool)
    }

    @objc private func colorClicked(_ sender: ColorDot) {
        setColor(sender.index)
    }
}

final class EditorWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class CanvasView: NSView {
    weak var host: AnnotationEditor?
    var live: Stroke?
    var previewStrokes: [Stroke] = []
    private let image: CGImage

    init(image: CGImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        let cursor: NSCursor = host?.currentTool == .text ? .iBeam : .crosshair
        addCursorRect(bounds, cursor: cursor)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 0, bounds.height > 0, let ctx = NSGraphicsContext.current else { return }
        ctx.imageInterpolation = .high
        let cg = ctx.cgContext
        cg.saveGState()
        cg.interpolationQuality = .high
        let sx = bounds.width / CGFloat(image.width)
        let sy = bounds.height / CGFloat(image.height)
        cg.scaleBy(x: sx, y: sy)
        cg.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        AnnotationDraw.draw(strokes: previewStrokes, live: nil)
        host?.renderStrokesForCanvas()
        if let live { AnnotationDraw.draw(live) }
        cg.restoreGState()
    }

    private func imagePoint(from event: NSEvent) -> CGPoint {
        let viewPoint = convert(event.locationInWindow, from: nil)
        let sx = CGFloat(image.width) / max(bounds.width, 1)
        let sy = CGFloat(image.height) / max(bounds.height, 1)
        return CGPoint(x: viewPoint.x * sx, y: viewPoint.y * sy)
    }

    override func mouseDown(with event: NSEvent) {
        guard let host else { return }
        let viewPoint = convert(event.locationInWindow, from: nil)
        if host.currentTool == .text {
            host.placeText(at: viewPoint)
            return
        }
        host.beginStroke(at: imagePoint(from: event))
    }

    override func mouseDragged(with event: NSEvent) {
        guard host?.currentTool != .text else { return }
        let shift = event.modifierFlags.contains(.shift)
        host?.extendStroke(to: imagePoint(from: event), shift: shift)
    }

    override func mouseUp(with event: NSEvent) {
        guard host?.currentTool != .text else { return }
        let shift = event.modifierFlags.contains(.shift)
        host?.extendStroke(to: imagePoint(from: event), shift: shift)
        host?.endStroke()
    }
}

extension AnnotationEditor {
    fileprivate func renderStrokesForCanvas() {
        AnnotationDraw.draw(strokes: strokes, live: nil)
    }
}

final class ToolButton: NSButton {
    let tool: AnnotateTool
    var isChosen = false {
        didSet { apply() }
    }

    init(tool: AnnotateTool) {
        self.tool = tool
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 7
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.title)?
            .withSymbolConfiguration(config)
        toolTip = "\(tool.title) (\(tool.shortcut))"
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 30).isActive = true
        heightAnchor.constraint(equalToConstant: 28).isActive = true
        apply()
    }

    required init?(coder: NSCoder) { nil }

    private func apply() {
        contentTintColor = isChosen ? .controlAccentColor : .white
        layer?.backgroundColor = isChosen
            ? NSColor.controlAccentColor.withAlphaComponent(0.28).cgColor
            : NSColor.white.withAlphaComponent(0.06).cgColor
    }
}

final class ColorDot: NSButton {
    let index: Int
    let swatch: NSColor
    var isChosen = false { didSet { needsDisplay = true } }

    init(index: Int, color: NSColor) {
        self.index = index
        swatch = color
        super.init(frame: .zero)
        isBordered = false
        title = ""
        toolTip = "Màu"
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 20).isActive = true
        heightAnchor.constraint(equalToConstant: 20).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let inset: CGFloat = isChosen ? 1 : 3
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let path = NSBezierPath(ovalIn: rect)
        swatch.setFill()
        path.fill()
        NSColor.white.withAlphaComponent(isChosen ? 0.95 : 0.45).setStroke()
        path.lineWidth = isChosen ? 1.6 : 1
        path.stroke()
    }
}

final class WidthPreview: NSView {
    var color: NSColor = .white { didSet { needsDisplay = true } }
    var lineWidth: CGFloat = 4 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let diameter = min(bounds.height - 2, max(2, lineWidth))
        let rect = CGRect(
            x: (bounds.width - diameter) / 2,
            y: (bounds.height - diameter) / 2,
            width: diameter,
            height: diameter
        )
        color.setFill()
        NSBezierPath(ovalIn: rect).fill()
    }
}
