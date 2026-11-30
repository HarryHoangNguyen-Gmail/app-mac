import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

enum CtrlKeyRewrite {
    static let keyC: Int64 = Int64(kVK_ANSI_C)
    static let keyV: Int64 = Int64(kVK_ANSI_V)

    static func shouldRewrite(keyCode: Int64, flags: CGEventFlags, skipApp: Bool) -> Bool {
        guard !skipApp else { return false }
        guard keyCode == keyC || keyCode == keyV else { return false }
        guard flags.contains(.maskControl) else { return false }
        if flags.contains(.maskCommand) || flags.contains(.maskAlternate) || flags.contains(.maskShift) {
            return false
        }
        return true
    }

    static func commandFlags(replacing flags: CGEventFlags) -> CGEventFlags {
        var updated = flags
        updated.remove(.maskControl)
        updated.insert(.maskCommand)
        return updated
    }
}

/// Đổi Ctrl+C / Ctrl+V thành ⌘C / ⌘V cho mọi app, kể cả Finder.
final class CtrlClipboard {
    static let shared = CtrlClipboard()

    private let enabledKey = "markshot.ctrlCV"
    private let state = TapState()
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var frontmostObserver: NSObjectProtocol?
    private var trustTimer: Timer?
    private(set) var tapIsRunning = false
    var onStatusChange: (() -> Void)?

    private let skippedBundles: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
    ]

    private init() {}

    var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: enabledKey)
    }

    var isTrusted: Bool { AXIsProcessTrusted() }

    func applySavedPreference() {
        state.set(enabled: isEnabled, skip: frontmostShouldSkip())
        observeFrontmost()
        guard isEnabled else {
            ProbeLog.shared.write("status enabled=false trusted=\(isTrusted) tap=false")
            return
        }
        startTap()
        if tap == nil {
            prompt()
            watchTrust()
        }
        ProbeLog.shared.write("status enabled=true trusted=\(isTrusted) tap=\(tapIsRunning)")
        onStatusChange?()
    }

    @MainActor
    func toggle() {
        let next = !isEnabled
        UserDefaults.standard.set(next, forKey: enabledKey)
        state.setEnabled(next)
        if next {
            if isTrusted {
                startTap()
            } else {
                prompt()
                if !isTrusted {
                    Alerts.show(
                        title: "Cần quyền Điều khiển",
                        message: "Để Ctrl+C và Ctrl+V chép, dán ở mọi nơi, hãy bật MarkShot trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Điều khiển.",
                        offerSettings: false
                    )
                    openAccessibilitySettings()
                } else {
                    startTap()
                }
            }
        } else {
            stopTap()
        }
    }

    func promptAndOpenSettings() {
        prompt()
        openAccessibilitySettings()
        if isTrusted {
            startTap()
        }
    }

    private func prompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func openAccessibilitySettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
        ]
        for raw in candidates {
            guard let url = URL(string: raw) else { continue }
            if NSWorkspace.shared.open(url) { return }
        }
    }

    private func observeFrontmost() {
        guard frontmostObserver == nil else { return }
        frontmostObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self.state.setSkip(self.shouldSkip(app?.bundleIdentifier))
        }
    }

    private func frontmostShouldSkip() -> Bool {
        shouldSkip(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    private func shouldSkip(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return skippedBundles.contains(bundleID)
    }

    private func startTap() {
        if tap != nil { return }
        state.set(enabled: true, skip: frontmostShouldSkip())
        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        guard let created = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, _ in
                CtrlClipboard.handle(type: type, event: event)
            },
            userInfo: nil
        ) else {
            tapIsRunning = false
            return
        }
        tap = created
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: created, enable: true)
        tapIsRunning = true
    }

    private func watchTrust() {
        guard trustTimer == nil else { return }
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.adoptTrust()
        }
    }

    private func adoptTrust() {
        guard isEnabled, tap == nil else { return }
        startTap()
        guard tap != nil else { return }
        ProbeLog.shared.write("status enabled=true trusted=\(isTrusted) tap=true")
        onStatusChange?()
    }

    private func stopTap() {
        state.setEnabled(false)
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        tapIsRunning = false
    }

    private static func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = CtrlClipboard.shared.tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if ProbeLog.shared.isEnabled, type == .keyDown || type == .flagsChanged {
            ProbeLog.shared.add(KeyDescribe.line(source: "hệ thống", kind: type == .keyDown ? "bấm" : "giữ", keyCode: keyCode, flags: event.flags))
        }
        let (enabled, skip) = CtrlClipboard.shared.state.snapshot()
        guard enabled, type == .keyDown || type == .keyUp else { return Unmanaged.passUnretained(event) }
        guard CtrlKeyRewrite.shouldRewrite(keyCode: keyCode, flags: event.flags, skipApp: skip) else {
            return Unmanaged.passUnretained(event)
        }
        event.flags = CtrlKeyRewrite.commandFlags(replacing: event.flags)
        return Unmanaged.passUnretained(event)
    }
}

private final class TapState: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = false
    private var skip = false

    func set(enabled: Bool, skip: Bool) {
        lock.lock()
        self.enabled = enabled
        self.skip = skip
        lock.unlock()
    }

    func setEnabled(_ enabled: Bool) {
        lock.lock()
        self.enabled = enabled
        lock.unlock()
    }

    func setSkip(_ skip: Bool) {
        lock.lock()
        self.skip = skip
        lock.unlock()
    }

    func snapshot() -> (enabled: Bool, skip: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (enabled, skip)
    }
}

enum KeyDescribe {
    static func line(source: String, kind: String, keyCode: Int64, flags: CGEventFlags) -> String {
        let key = keyName(keyCode)
        let mods = modifierNames(flags)
        let held = mods.isEmpty ? "không giữ phím phụ" : "đang giữ \(mods.joined(separator: " + "))"
        var text = "[\(source)] \(kind) \(key) · \(held) · mã \(keyCode) · cờ 0x\(String(flags.rawValue, radix: 16))"
        text += "\n" + verdict(keyCode: keyCode, flags: flags, kind: kind)
        return text
    }

    static func verdict(keyCode: Int64, flags: CGEventFlags, kind: String) -> String {
        if kind == "giữ" {
            switch keyCode {
            case 59, 62: return "Đây đúng là phím Control (Ctrl)."
            case 55, 54: return "Đây là phím Command ⌘. macOS dùng phím này để chép và dán, không phải Ctrl."
            case 58, 61: return "Đây là phím Option ⌥, không phải Ctrl."
            case 56, 60: return "Đây là phím Shift, không phải Ctrl."
            case 63: return "Đây là phím Fn / Globe, không phải Ctrl."
            default: return "Phím giữ này không phải Control."
            }
        }
        let letter = keyCode == CtrlKeyRewrite.keyC ? "C" : keyCode == CtrlKeyRewrite.keyV ? "V" : nil
        if let letter {
            if flags.contains(.maskControl), !flags.contains(.maskCommand) {
                return "Đây đúng là Ctrl+\(letter). Khi bộ nghe phím đang chạy, MarkShot đổi thành ⌘\(letter)."
            }
            if flags.contains(.maskCommand), !flags.contains(.maskControl) {
                return "Đây là ⌘\(letter), tức phím Command, không phải Ctrl."
            }
            if flags.contains(.maskControl), flags.contains(.maskCommand) {
                return "Phím này đang gửi cả Control và Command cùng lúc."
            }
            if flags.contains(.maskAlternate) {
                return "Đây là Option+\(letter), không phải Ctrl+\(letter)."
            }
        }
        if flags.contains(.maskControl) { return "Control đang được giữ." }
        if flags.contains(.maskCommand) { return "Command ⌘ đang được giữ." }
        return "Không thấy Control trong tổ hợp này."
    }

    static func modifierNames(_ flags: CGEventFlags) -> [String] {
        var names: [String] = []
        if flags.contains(.maskControl) { names.append("Control") }
        if flags.contains(.maskCommand) { names.append("Command ⌘") }
        if flags.contains(.maskAlternate) { names.append("Option ⌥") }
        if flags.contains(.maskShift) { names.append("Shift") }
        if flags.contains(.maskSecondaryFn) { names.append("Fn") }
        if flags.contains(.maskAlphaShift) { names.append("Caps Lock") }
        return names
    }

    static func keyName(_ keyCode: Int64) -> String {
        switch keyCode {
        case 59: return "Control trái"
        case 62: return "Control phải"
        case 55: return "Command ⌘ trái"
        case 54: return "Command ⌘ phải"
        case 58: return "Option ⌥ trái"
        case 61: return "Option ⌥ phải"
        case 56: return "Shift trái"
        case 60: return "Shift phải"
        case 63: return "Fn / Globe"
        default:
            let code = UInt16(clamping: keyCode)
            return KeyNaming.glyph(keyCode: code)
        }
    }
}

final class ProbeLog: @unchecked Sendable {
    static let shared = ProbeLog()
    private let lock = NSLock()
    private var lines: [String] = []
    private(set) var isEnabled = false
    private let path = "/tmp/markshot-keys.log"

    func setEnabled(_ enabled: Bool) {
        lock.lock()
        isEnabled = enabled
        lock.unlock()
    }

    func add(_ line: String) {
        lock.lock()
        guard isEnabled else {
            lock.unlock()
            return
        }
        lines.append(line)
        if lines.count > 30 { lines.removeFirst(lines.count - 30) }
        lock.unlock()
    }

    func drain() -> [String] {
        lock.lock()
        let copy = lines
        lines.removeAll()
        lock.unlock()
        return copy
    }

    func write(_ line: String) {
        let text = line + "\n"
        guard let data = text.data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: path),
           let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }
}

@MainActor
final class KeyProbe: NSObject, NSWindowDelegate {
    static let shared = KeyProbe()

    private var window: NSWindow?
    private var statusLabel: NSTextField?
    private var resultLabel: NSTextField?
    private var historyLabel: NSTextField?
    private var monitor: Any?
    private var timer: Timer?
    private var history: [String] = []

    func show() {
        NSApp.setActivationPolicy(.regular)
        if window == nil { window = makeWindow() }
        refreshStatus()
        ProbeLog.shared.setEnabled(true)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
                let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                let kind = event.type == .keyDown ? "bấm" : "giữ"
                let line = KeyDescribe.line(source: "cửa sổ", kind: kind, keyCode: Int64(event.keyCode), flags: flags)
                self?.showLine(line)
                return event
            }
        }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                let lines = ProbeLog.shared.drain()
                Task { @MainActor in
                    for line in lines { self?.showLine(line) }
                    self?.refreshStatus()
                }
            }
        }
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func refreshStatus() {
        let trust = CtrlClipboard.shared.isTrusted ? "đã có quyền Điều khiển" : "CHƯA có quyền Điều khiển"
        let tap = CtrlClipboard.shared.tapIsRunning ? "bộ nghe phím đang chạy" : "bộ nghe phím chưa chạy"
        statusLabel?.stringValue = "\(trust). \(tap)."
        guard history.isEmpty else { return }
        if CtrlClipboard.shared.tapIsRunning {
            resultLabel?.stringValue = "Bản mới đang chạy. Ctrl+C sẽ chép và Ctrl+V sẽ dán."
        } else {
            resultLabel?.stringValue = "Bản mới đang chạy. Ctrl+C chưa vào clipboard vì macOS chưa cho MarkShot đổi phím."
        }
    }

    func windowWillClose(_ notification: Notification) {
        ProbeLog.shared.setEnabled(false)
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        timer?.invalidate()
        timer = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }

    private func showLine(_ line: String) {
        let parts = line.split(separator: "\n", maxSplits: 1).map(String.init)
        resultLabel?.stringValue = parts.last ?? line
        history.append(parts.first ?? line)
        if history.count > 8 { history.removeFirst(history.count - 8) }
        historyLabel?.stringValue = history.joined(separator: "\n")
        ProbeLog.shared.write(line.replacingOccurrences(of: "\n", with: " | "))
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "MarkShot đang chạy"
        window.level = .floating
        window.delegate = self
        let content = NSView(frame: window.contentView?.bounds ?? .zero)
        content.autoresizingMask = [.width, .height]

        let hint = NSTextField(wrappingLabelWithString: "Đây là bản vừa dựng lại. Nhấn Ctrl+C trong cửa sổ này để thấy phím. Muốn chép ở Finder thì phải bật quyền Điều khiển cho đúng bản này.")
        hint.frame = NSRect(x: 20, y: 300, width: 580, height: 40)
        hint.font = .systemFont(ofSize: 13)

        let status = NSTextField(labelWithString: "")
        status.frame = NSRect(x: 20, y: 270, width: 580, height: 22)
        status.font = .systemFont(ofSize: 13, weight: .semibold)
        statusLabel = status

        let result = NSTextField(wrappingLabelWithString: "Chưa nhận phím nào.")
        result.frame = NSRect(x: 20, y: 180, width: 580, height: 80)
        result.font = .systemFont(ofSize: 22, weight: .medium)
        resultLabel = result

        let history = NSTextField(wrappingLabelWithString: "")
        history.frame = NSRect(x: 20, y: 20, width: 580, height: 150)
        history.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        history.textColor = .secondaryLabelColor
        historyLabel = history

        content.addSubview(hint)
        content.addSubview(status)
        content.addSubview(result)
        content.addSubview(history)
        window.contentView = content
        return window
    }
}
