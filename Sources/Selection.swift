import AppKit

@MainActor
final class SelectionController {
    var onSelect: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private var windows: [SelectionWindow] = []
    private var monitor: Any?
    private var finished = false

    func start() {
        finished = false
        for screen in NSScreen.screens {
            let window = SelectionWindow(screen: screen)
            window.onSelect = { [weak self] rect in
                self?.complete(with: rect)
            }
            window.onCancel = { [weak self] in
                self?.cancel()
            }
            windows.append(window)
            window.orderFrontRegardless()
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKeyAndOrderFront(nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.windows.contains(where: { $0 === event.window }) || event.window == nil else {
                return event
            }
            if event.keyCode == 53 {
                self.cancel()
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 {
                let mouse = NSEvent.mouseLocation
                let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
                if let screen {
                    self.complete(with: screen.frame)
                }
                return nil
            }
            return event
        }
    }

    func teardown() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows.removeAll()
    }

    private func complete(with rect: CGRect) {
        guard !finished else { return }
        finished = true
        teardown()
        onSelect?(rect)
    }

    private func cancel() {
        guard !finished else { return }
        finished = true
        teardown()
        onCancel?()
    }
}

final class SelectionWindow: NSWindow {
    var onSelect: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        setFrame(screen.frame, display: false)
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isExcludedFromWindowsMenu = true
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        let canvas = SelectionCanvas(frame: NSRect(origin: .zero, size: screen.frame.size))
        canvas.onSelect = { [weak self] rect in self?.onSelect?(rect) }
        canvas.onCancel = { [weak self] in self?.onCancel?() }
        contentView = canvas
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

final class SelectionCanvas: NSView {
    var onSelect: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    private var anchor: CGPoint?
    private var selection: CGRect?
    private let hint = HintPill()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(hint)
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override func layout() {
        super.layout()
        let size = hint.fittingSize
        let width = min(bounds.width - 32, max(size.width, 420))
        hint.frame = NSRect(
            x: (bounds.width - width) / 2,
            y: bounds.height - size.height - 36,
            width: width,
            height: max(size.height, 36)
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSColor.black.withAlphaComponent(0.38)
        if let selection, selection.width > 1, selection.height > 1 {
            let path = NSBezierPath(rect: bounds)
            path.appendRect(selection)
            path.windingRule = .evenOdd
            dim.setFill()
            path.fill()

            let border = NSBezierPath(rect: selection.insetBy(dx: 0.5, dy: 0.5))
            NSColor.black.withAlphaComponent(0.85).setStroke()
            border.lineWidth = 3
            border.stroke()
            NSColor.white.setStroke()
            border.lineWidth = 1.5
            border.stroke()
            drawBadge(for: selection)
        } else {
            dim.setFill()
            bounds.fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.buttonNumber == 1 {
            onCancel?()
            return
        }
        anchor = convert(event.locationInWindow, from: nil)
        selection = CGRect(origin: anchor ?? .zero, size: .zero)
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        let point = convert(event.locationInWindow, from: nil)
        selection = CGRect(
            x: min(anchor.x, point.x),
            y: min(anchor.y, point.y),
            width: abs(point.x - anchor.x),
            height: abs(point.y - anchor.y)
        )
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let anchor else { return }
        let point = convert(event.locationInWindow, from: nil)
        let rect = CGRect(
            x: min(anchor.x, point.x),
            y: min(anchor.y, point.y),
            width: abs(point.x - anchor.x),
            height: abs(point.y - anchor.y)
        )
        self.anchor = nil
        guard rect.width >= 8, rect.height >= 8, let window else {
            selection = nil
            needsDisplay = true
            return
        }
        let screenRect = window.convertToScreen(convert(rect, to: nil))
        onSelect?(screenRect)
    }

    private func drawBadge(for rect: CGRect) {
        let scale = window?.backingScaleFactor ?? 2
        let text = "\(Int((rect.width * scale).rounded())) × \(Int((rect.height * scale).rounded()))"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let string = NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: NSColor.white]
        )
        let textSize = string.size()
        let badge = NSSize(width: textSize.width + 16, height: textSize.height + 8)
        var origin = NSPoint(x: rect.midX - badge.width / 2, y: rect.maxY + 8)
        if origin.y + badge.height > bounds.height - 8 {
            origin.y = rect.minY - badge.height - 8
        }
        origin.x = min(max(8, origin.x), bounds.width - badge.width - 8)
        origin.y = min(max(8, origin.y), bounds.height - badge.height - 8)
        let badgeRect = NSRect(origin: origin, size: badge)
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: badgeRect, xRadius: 6, yRadius: 6).fill()
        string.draw(
            at: NSPoint(
                x: badgeRect.midX - textSize.width / 2,
                y: badgeRect.midY - textSize.height / 2
            )
        )
    }
}

final class HintPill: NSVisualEffectView {
    private let label = NSTextField(labelWithString: "Kéo để chọn vùng    ·    Enter chụp cả màn hình    ·    Esc hủy")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var fittingSize: NSSize {
        let text = label.intrinsicContentSize
        return NSSize(width: text.width + 32, height: text.height + 16)
    }
}
