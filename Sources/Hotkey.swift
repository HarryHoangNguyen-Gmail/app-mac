import AppKit
import Carbon

struct HotkeyConfig: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let `default` = HotkeyConfig(
        keyCode: UInt32(kVK_ANSI_S),
        modifiers: UInt32(controlKey | optionKey)
    )

    var cocoaFlags: NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags()
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        return flags
    }

    var displayString: String {
        KeyNaming.display(keyCode: UInt16(keyCode), flags: cocoaFlags)
    }
}

enum KeyNaming {
    static func display(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> String {
        var parts: [String] = []
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }
        parts.append(glyph(keyCode: keyCode))
        return parts.joined()
    }

    static func glyph(keyCode: UInt16) -> String {
        switch Int(keyCode) {
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Space: return "Space"
        case kVK_Delete: return "⌫"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default:
            return ansiLabel(keyCode: keyCode) ?? unicode(keyCode: keyCode)?.uppercased() ?? "Phím \(keyCode)"
        }
    }

    private static func ansiLabel(keyCode: UInt16) -> String? {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Grave: return "`"
        default: return nil
        }
    }

    static func menuEquivalent(keyCode: UInt16) -> String? {
        switch Int(keyCode) {
        case kVK_Return: return "\r"
        case kVK_Tab: return "\t"
        case kVK_Space: return " "
        case kVK_Delete: return "\u{8}"
        case kVK_LeftArrow: return String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        case kVK_RightArrow: return String(UnicodeScalar(NSRightArrowFunctionKey)!)
        case kVK_UpArrow: return String(UnicodeScalar(NSUpArrowFunctionKey)!)
        case kVK_DownArrow: return String(UnicodeScalar(NSDownArrowFunctionKey)!)
        default:
            if let label = ansiLabel(keyCode: keyCode), label.count == 1 {
                return label.lowercased()
            }
            guard let text = unicode(keyCode: keyCode), text.count == 1 else { return nil }
            return text.lowercased()
        }
    }

    private static func unicode(keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKey: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let base = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
                return -1
            }
            return UCKeyTranslate(
                base,
                keyCode,
                UInt16(kUCKeyActionDisplay),
                0,
                UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &deadKey,
                chars.count,
                &length,
                &chars
            )
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length)
    }
}

final class HotkeyCenter {
    static let shared = HotkeyCenter()

    var onFire: (() -> Void)?
    private(set) var current: HotkeyConfig
    private var hotKey: EventHotKeyRef?
    private var handlerInstalled = false
    private var suspended = false
    private var armed = true

    private let defaultsKeyCode = "markshot.hotkey.keyCode"
    private let defaultsModifiers = "markshot.hotkey.modifiers"

    private init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: defaultsKeyCode) != nil {
            current = HotkeyConfig(
                keyCode: UInt32(defaults.integer(forKey: defaultsKeyCode)),
                modifiers: UInt32(defaults.integer(forKey: defaultsModifiers))
            )
        } else {
            current = .default
        }
    }

    func setArmed(_ armed: Bool) {
        self.armed = armed
        guard handlerInstalled else { return }
        if armed, !suspended {
            _ = register(current)
        } else if !armed {
            unregister()
        }
    }

    func start() {
        installHandler()
        guard armed else { return }
        if register(current) {
            debugLog("HOTKEY_OK \(current.displayString)")
            return
        }
        debugLog("HOTKEY_FAIL \(current.displayString)")
        current = .default
        _ = register(current)
    }

    private func debugLog(_ message: String) {
        guard ProcessInfo.processInfo.environment["MARKSHOT_DEBUG"] == "1" else { return }
        fputs(message + "\n", stderr)
    }

    func suspend() {
        suspended = true
        unregister()
    }

    @discardableResult
    func resume() -> Bool {
        suspended = false
        guard armed else { return true }
        if register(current) { return true }
        current = .default
        UserDefaults.standard.set(Int(current.keyCode), forKey: defaultsKeyCode)
        UserDefaults.standard.set(Int(current.modifiers), forKey: defaultsModifiers)
        return register(current)
    }

    @discardableResult
    func update(_ config: HotkeyConfig) -> Bool {
        guard register(config) else { return false }
        current = config
        let defaults = UserDefaults.standard
        defaults.set(Int(config.keyCode), forKey: defaultsKeyCode)
        defaults.set(Int(config.modifiers), forKey: defaultsModifiers)
        return true
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                DispatchQueue.main.async {
                    HotkeyCenter.shared.onFire?()
                }
                return noErr
            },
            1,
            &spec,
            nil,
            nil
        )
    }

    @discardableResult
    private func register(_ config: HotkeyConfig) -> Bool {
        unregister()
        if suspended || !armed { return true }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4D6B5368, id: 1)
        let status = RegisterEventHotKey(
            config.keyCode,
            config.modifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr else { return false }
        hotKey = ref
        return true
    }

    private func unregister() {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
    }
}

@MainActor
final class ShortcutPanel: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let valueLabel = NSTextField(labelWithString: "")
    private let messageLabel = NSTextField(labelWithString: "")
    private let recorder = RecorderWell()
    private var monitor: Any?

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 248),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Đổi phím tắt"
        window.delegate = self
        window.isReleasedWhenClosed = false
        build()
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        HotkeyCenter.shared.suspend()
        valueLabel.stringValue = HotkeyCenter.shared.current.displayString
        messageLabel.stringValue = "Nhấn tổ hợp mới. Esc để đóng."
        messageLabel.textColor = .secondaryLabelColor
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(recorder)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            return self.handle(event) ? nil : event
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        let saved = HotkeyCenter.shared.current
        let resumed = HotkeyCenter.shared.resume()
        let otherVisible = NSApp.windows.contains { $0 !== self.window && $0.isVisible }
        if !otherVisible {
            NSApp.setActivationPolicy(.accessory)
        }
        guard resumed else { return }
        if HotkeyCenter.shared.current != saved {
            Alerts.show(
                title: "Không gán được phím tắt",
                message: "\(saved.displayString) đang được ứng dụng khác dùng. MarkShot trở lại \(HotkeyConfig.default.displayString)."
            )
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            window.close()
            return true
        }
        let ignored: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        if ignored.contains(event.keyCode) { return true }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let carbon = carbonModifiers(flags)
        let hasPrimary = flags.contains(.command) || flags.contains(.option) || flags.contains(.control)
        guard hasPrimary else {
            messageLabel.stringValue = "Cần có ⌘, ⌥ hoặc ⌃"
            messageLabel.textColor = .systemOrange
            return true
        }
        let config = HotkeyConfig(keyCode: UInt32(event.keyCode), modifiers: carbon)
        guard HotkeyCenter.shared.update(config) else {
            messageLabel.stringValue = "Phím này đang được ứng dụng khác dùng"
            messageLabel.textColor = .systemOrange
            return true
        }
        valueLabel.stringValue = config.displayString
        messageLabel.stringValue = "Đã lưu"
        messageLabel.textColor = .systemGreen
        recorder.needsDisplay = true
        return true
    }

    private func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var value: UInt32 = 0
        if flags.contains(.command) { value |= UInt32(cmdKey) }
        if flags.contains(.shift) { value |= UInt32(shiftKey) }
        if flags.contains(.option) { value |= UInt32(optionKey) }
        if flags.contains(.control) { value |= UInt32(controlKey) }
        return value
    }

    private func build() {
        let title = NSTextField(labelWithString: "Phím tắt chụp màn hình")
        title.font = .systemFont(ofSize: 13, weight: .semibold)

        let hint = NSTextField(wrappingLabelWithString: "Dùng để gọi chọn vùng từ bất kỳ ứng dụng nào. Phím tắt mặc định là ⌃⌥S.")
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor

        valueLabel.font = .systemFont(ofSize: 28, weight: .semibold)
        valueLabel.alignment = .center
        valueLabel.stringValue = HotkeyCenter.shared.current.displayString

        messageLabel.font = .systemFont(ofSize: 12)
        messageLabel.alignment = .center

        let done = NSButton(title: "Xong", target: self, action: #selector(close))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"

        recorder.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [title, hint, recorder, messageLabel, done])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(14, after: hint)
        stack.setCustomSpacing(6, after: recorder)
        stack.translatesAutoresizingMaskIntoConstraints = false
        recorder.addSubview(valueLabel)

        window.contentView = NSView()
        window.contentView?.addSubview(stack)
        guard let content = window.contentView else { return }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            recorder.widthAnchor.constraint(equalTo: stack.widthAnchor),
            recorder.heightAnchor.constraint(equalToConstant: 64),
            valueLabel.centerXAnchor.constraint(equalTo: recorder.centerXAnchor),
            valueLabel.centerYAnchor.constraint(equalTo: recorder.centerYAnchor),
            messageLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        done.setContentHuggingPriority(.required, for: .horizontal)
    }

    @objc private func close() {
        window.close()
    }
}

final class RecorderWell: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {}
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(window?.firstResponder === self ? 0.9 : 0.35).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        return true
    }
    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        return true
    }
}
