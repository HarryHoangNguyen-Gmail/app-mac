import AppKit
import ServiceManagement

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--self-test") {
            let ok = AnnotationSelfTest.run()
            exit(ok ? 0 : 1)
        }
        let running = NSRunningApplication.runningApplications(
            withBundleIdentifier: Bundle.main.bundleIdentifier ?? "app.markshot.mac"
        ).filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !running.isEmpty {
            running.first?.activate()
            exit(0)
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let session = Session()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        ProcessInfo.processInfo.disableAutomaticTermination("MarkShot chạy ở thanh menu")
        ProcessInfo.processInfo.disableSuddenTermination()
        session.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@MainActor
final class Session: NSObject {
    private let status = StatusBar()
    private var selection: SelectionController?
    private var editor: AnnotationEditor?
    private var shortcutPanel: ShortcutPanel?
    private var token = UUID()
    private var askedForPermission = false
    private(set) var captureEnabled = true

    func start() {
        if UserDefaults.standard.object(forKey: "markshot.captureEnabled") != nil {
            captureEnabled = UserDefaults.standard.bool(forKey: "markshot.captureEnabled")
        }
        status.session = self
        status.install()
        HotkeyCenter.shared.setArmed(captureEnabled)
        HotkeyCenter.shared.onFire = { [weak self] in
            guard let self, self.captureEnabled else { return }
            self.captureRegion()
        }
        HotkeyCenter.shared.start()
        CtrlClipboard.shared.onStatusChange = { [weak self] in
            self?.status.reload()
            KeyProbe.shared.refreshStatus()
        }
        CtrlClipboard.shared.applySavedPreference()
        let args = CommandLine.arguments
        if args.contains("--preview") {
            present(Shot.preview(), on: NSScreen.main ?? NSScreen.screens[0])
        } else if args.contains("--preview-selection") {
            beginSelection(synthetic: true)
        } else if args.contains("--key-test") || !CtrlClipboard.shared.tapIsRunning {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                KeyProbe.shared.show()
            }
        } else if !UserDefaults.standard.bool(forKey: "markshot.didWelcome") {
            UserDefaults.standard.set(true, forKey: "markshot.didWelcome")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.status.openMenu()
            }
        }
    }

    @objc func captureRegion() {
        guard captureEnabled else { return }
        beginSelection(synthetic: false)
    }

    @objc func captureFullScreen() {
        guard captureEnabled else { return }
        let my = UUID()
        token = my
        guard ensurePermission() else { return }
        dismissEditor()
        selection?.teardown()
        selection = nil
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        status.setIcon(.busy)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard self.token == my else { return }
            await self.capture(rect: screen.frame, token: my)
        }
    }

    @objc func editShortcut() {
        if shortcutPanel == nil { shortcutPanel = ShortcutPanel() }
        shortcutPanel?.show()
    }

    @objc func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            Alerts.show(
                title: "Không đổi được mục đăng nhập",
                message: "Hãy để MarkShot trong thư mục Ứng dụng rồi thử lại.\n\(error.localizedDescription)"
            )
        }
    }

    @objc func openPermissions() {
        _ = Permissions.request()
        Permissions.openSettings()
    }

    @objc func toggleCapture() {
        captureEnabled.toggle()
        UserDefaults.standard.set(captureEnabled, forKey: "markshot.captureEnabled")
        HotkeyCenter.shared.setArmed(captureEnabled)
        status.setCaptureEnabled(captureEnabled)
        guard !captureEnabled else { return }
        NSApp.setActivationPolicy(.accessory)
        token = UUID()
        selection?.teardown()
        selection = nil
        dismissEditor()
        status.setIcon(.idle)
    }

    @objc func toggleCtrlCV() {
        CtrlClipboard.shared.toggle()
    }

    @objc func openAccessibility() {
        CtrlClipboard.shared.promptAndOpenSettings()
    }

    @objc func showKeyProbe() {
        KeyProbe.shared.show()
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    private func beginSelection(synthetic: Bool) {
        let my = UUID()
        token = my
        if !synthetic && !ensurePermission() { return }
        dismissEditor()
        selection?.teardown()
        let controller = SelectionController()
        selection = controller
        controller.onCancel = { [weak self] in
            guard let self, self.token == my else { return }
            self.selection = nil
            self.status.setIcon(.idle)
            NSApp.setActivationPolicy(.accessory)
        }
        controller.onSelect = { [weak self] rect in
            guard let self, self.token == my else { return }
            self.selection = nil
            if synthetic {
                self.present(Self.syntheticShot(rect), on: Self.screen(containing: rect))
                return
            }
            Task { @MainActor in
                await self.capture(rect: rect, token: my)
            }
        }
        controller.start()
    }

    private func capture(rect: CGRect, token: UUID) async {
        guard self.token == token else { return }
        status.setIcon(.busy)
        try? await Task.sleep(nanoseconds: 90_000_000)
        guard self.token == token else { return }
        do {
            guard #available(macOS 26.0, *) else { throw CaptureError.unsupported }
            let shot = try await ScreenGrab.capture(cocoaRect: rect)
            guard self.token == token else { return }
            present(shot, on: Self.screen(containing: rect))
        } catch {
            status.setIcon(.idle)
            let needsSettings = !Permissions.granted
            Alerts.show(
                title: "Không chụp được",
                message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription,
                offerSettings: needsSettings
            )
        }
    }

    private func present(_ shot: Shot, on screen: NSScreen) {
        let editor = AnnotationEditor(shot: shot, screen: screen)
        self.editor = editor
        editor.onCopied = { [weak self] in
            self?.editor = nil
            self?.status.setIcon(.success)
        }
        editor.onCancel = { [weak self] in
            self?.editor = nil
            self?.status.setIcon(.idle)
        }
        status.setIcon(.idle)
        DispatchQueue.main.async {
            editor.show()
        }
    }

    private func dismissEditor() {
        let current = editor
        editor = nil
        current?.onCopied = nil
        current?.onCancel = nil
        current?.closeWithoutCopy()
    }

    private func ensurePermission() -> Bool {
        if Permissions.granted { return true }
        if !askedForPermission {
            askedForPermission = true
            _ = Permissions.request()
            return false
        }
        Alerts.show(
            title: "Cần quyền ghi màn hình",
            message: "Bật MarkShot trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Ghi màn hình, rồi chụp lại.",
            offerSettings: true
        )
        return false
    }

    private static func screen(containing rect: CGRect) -> NSScreen {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }

    private static func syntheticShot(_ rect: CGRect) -> Shot {
        let scale: CGFloat = 2
        let width = max(2, Int((rect.width * scale).rounded()))
        let height = max(2, Int((rect.height * scale).rounded()))
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        ctx?.setFillColor(NSColor(srgbRed: 0.86, green: 0.9, blue: 0.95, alpha: 1).cgColor)
        ctx?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = ctx?.makeImage() ?? Shot.preview().image
        return Shot(image: image, logicalSize: rect.size)
    }
}

@MainActor
final class StatusBar: NSObject, NSMenuDelegate {
    weak var session: Session?
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let captureItem = NSMenuItem(title: "Chụp vùng màn hình", action: #selector(Session.captureRegion), keyEquivalent: "")
    private let fullItem = NSMenuItem(title: "Chụp cả màn hình", action: #selector(Session.captureFullScreen), keyEquivalent: "")
    private let captureToggle = NSMenuItem(title: "Bật chụp màn hình", action: #selector(Session.toggleCapture), keyEquivalent: "")
    private let shortcutItem = NSMenuItem(title: "Đổi phím tắt…", action: #selector(Session.editShortcut), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Mở khi đăng nhập", action: #selector(Session.toggleLogin), keyEquivalent: "")
    private let ctrlItem = NSMenuItem(title: "Ctrl+C / Ctrl+V để chép và dán", action: #selector(Session.toggleCtrlCV), keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(title: "Cần quyền Điều khiển…", action: #selector(Session.openAccessibility), keyEquivalent: "")
    private let keyTestItem = NSMenuItem(title: "Thử bàn phím…", action: #selector(Session.showKeyProbe), keyEquivalent: "")
    private let permissionItem = NSMenuItem(title: "Chưa có quyền ghi màn hình…", action: #selector(Session.openPermissions), keyEquivalent: "")
    private var successTimer: Timer?
    private var captureEnabled = true

    func install() {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        let header = NSMenuItem(title: "MarkShot đang chạy", action: nil, keyEquivalent: "")
        header.isEnabled = false
        if let image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil) {
            image.isTemplate = true
            header.image = image
        }
        menu.addItem(header)
        permissionItem.target = session
        menu.addItem(permissionItem)
        menu.addItem(.separator())
        captureToggle.target = session
        captureItem.target = session
        fullItem.target = session
        shortcutItem.target = session
        loginItem.target = session
        ctrlItem.target = session
        accessibilityItem.target = session
        keyTestItem.target = session
        menu.addItem(captureToggle)
        menu.addItem(captureItem)
        menu.addItem(fullItem)
        menu.addItem(.separator())
        menu.addItem(shortcutItem)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(ctrlItem)
        menu.addItem(keyTestItem)
        menu.addItem(accessibilityItem)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Thoát", action: #selector(Session.quit), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = .command
        quit.target = session
        menu.addItem(quit)
        item.menu = menu
        captureEnabled = session?.captureEnabled ?? true
        setIcon(.idle)
        refresh()
    }

    func setCaptureEnabled(_ enabled: Bool) {
        captureEnabled = enabled
        item.button?.appearsDisabled = !enabled
        refresh()
    }

    func reload() {
        refresh()
    }

    func openMenu() {
        item.button?.performClick(nil)
    }

    func setIcon(_ state: BarIcon) {
        successTimer?.invalidate()
        successTimer = nil
        switch state {
        case .idle:
            applySymbol("camera.viewfinder")
            item.button?.appearsDisabled = !captureEnabled
        case .busy:
            applySymbol("ellipsis.circle")
            item.button?.appearsDisabled = false
        case .success:
            applySymbol("checkmark")
            item.button?.appearsDisabled = false
            successTimer = Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.setIcon(.idle) }
            }
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }

    private func refresh() {
        let config = HotkeyCenter.shared.current
        if let equivalent = KeyNaming.menuEquivalent(keyCode: UInt16(config.keyCode)) {
            captureItem.title = "Chụp vùng màn hình"
            captureItem.keyEquivalent = equivalent
            captureItem.keyEquivalentModifierMask = config.cocoaFlags
        } else {
            captureItem.keyEquivalent = ""
            captureItem.title = "Chụp vùng màn hình (\(config.displayString))"
        }
        let captureOn = session?.captureEnabled ?? captureEnabled
        captureEnabled = captureOn
        captureToggle.state = captureOn ? .on : .off
        captureItem.isEnabled = captureOn
        fullItem.isEnabled = captureOn
        shortcutItem.title = "Đổi phím tắt…    \(config.displayString)"
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        ctrlItem.state = CtrlClipboard.shared.isEnabled ? .on : .off
        let ctrlReady = CtrlClipboard.shared.isEnabled && CtrlClipboard.shared.tapIsRunning
        accessibilityItem.isHidden = !CtrlClipboard.shared.isEnabled || ctrlReady
        accessibilityItem.title = CtrlClipboard.shared.isTrusted
            ? "Chưa nghe được phím Ctrl…"
            : "Cần quyền Điều khiển…"
        permissionItem.isHidden = Permissions.granted
        var extra = captureOn ? config.displayString : "chụp màn hình đang tắt"
        if !Permissions.granted { extra += " · chưa có quyền ghi màn hình" }
        if CtrlClipboard.shared.isEnabled, !ctrlReady {
            extra += " · chưa có quyền Điều khiển"
        }
        item.button?.toolTip = "MarkShot đang chạy — \(extra)"
        if item.button?.image != nil, successTimer == nil {
            item.button?.appearsDisabled = !captureOn
        }
    }

    private func applySymbol(_ name: String) {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "MarkShot")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        item.button?.image = image
    }
}

enum BarIcon {
    case idle
    case busy
    case success
}
