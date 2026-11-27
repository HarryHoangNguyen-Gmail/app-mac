import AppKit
import ScreenCaptureKit

struct Shot {
    var image: CGImage
    var logicalSize: CGSize

    static func preview() -> Shot {
        let pixelsWide = 1400
        let pixelsHigh = 880
        guard let ctx = CGContext(
            data: nil,
            width: pixelsWide,
            height: pixelsHigh,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            fatalError("Không tạo được ảnh mẫu")
        }
        let bounds = CGRect(x: 0, y: 0, width: pixelsWide, height: pixelsHigh)
        ctx.setFillColor(NSColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1).cgColor)
        ctx.fill(bounds)
        ctx.setFillColor(NSColor(srgbRed: 0.18, green: 0.45, blue: 0.92, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: pixelsHigh - 88, width: pixelsWide, height: 88))
        ctx.setFillColor(NSColor.white.cgColor)
        let card = CGRect(x: 80, y: 120, width: 760, height: 560)
        ctx.fill(card)
        ctx.setFillColor(NSColor(srgbRed: 0.95, green: 0.55, blue: 0.22, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 920, y: 280, width: 380, height: 240))
        let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ns
        let title = NSAttributedString(
            string: "Ảnh mẫu — vẽ thử rồi chép",
            attributes: [
                .font: NSFont.systemFont(ofSize: 36, weight: .semibold),
                .foregroundColor: NSColor.white,
            ]
        )
        title.draw(at: NSPoint(x: 72, y: pixelsHigh - 62))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = ctx.makeImage() else { fatalError("Không tạo được ảnh mẫu") }
        return Shot(image: image, logicalSize: CGSize(width: 700, height: 440))
    }
}

enum DisplaySpace {
    /// ScreenCaptureKit dùng không gian màn hình gốc trên-trái, trục y đi xuống.
    /// AppKit dùng gốc dưới-trái của màn hình chính, trục y đi lên.
    static func fromCocoa(_ rect: CGRect) -> CGRect {
        guard let primary = NSScreen.screens.first else { return rect }
        return CGRect(
            x: rect.origin.x,
            y: primary.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    static func toCocoa(_ rect: CGRect) -> CGRect {
        fromCocoa(rect)
    }
}

enum CaptureError: LocalizedError {
    case permission
    case unsupported
    case empty
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .permission:
            return "Hãy bật MarkShot trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Ghi màn hình, rồi chụp lại."
        case .unsupported:
            return "Máy cần macOS 26 trở lên để chụp vùng màn hình."
        case .empty:
            return "Ảnh chụp trống. Thử chọn vùng khác."
        case .failed(let message):
            return message
        }
    }
}

enum Permissions {
    static var granted: Bool { CGPreflightScreenCaptureAccess() }

    static func request() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    static func openSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
        ]
        for raw in candidates {
            guard let url = URL(string: raw) else { continue }
            if NSWorkspace.shared.open(url) { return }
        }
    }
}

enum Alerts {
    @MainActor
    static func show(title: String, message: String, offerSettings: Bool = false) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        if offerSettings {
            alert.addButton(withTitle: "Mở Cài đặt")
            alert.addButton(withTitle: "Để sau")
        } else {
            alert.addButton(withTitle: "Đóng")
        }
        if alert.runModal() == .alertFirstButtonReturn && offerSettings {
            Permissions.openSettings()
        }
    }
}

@available(macOS 26.0, *)
enum ScreenGrab {
    static func capture(cocoaRect: CGRect) async throws -> Shot {
        let rect = cocoaRect.integral
        guard rect.width >= 2, rect.height >= 2 else { throw CaptureError.empty }
        guard Permissions.granted else { throw CaptureError.permission }

        let screen = NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.main
        let scale = screen?.backingScaleFactor ?? 2
        let displayRect = DisplaySpace.fromCocoa(rect)

        let config = SCScreenshotConfiguration()
        config.showsCursor = false
        config.dynamicRange = .sdr
        config.displayIntent = .local
        config.ignoreShadows = false
        config.width = Int((rect.width * scale).rounded())
        config.height = Int((rect.height * scale).rounded())

        let output: SCScreenshotOutput
        do {
            output = try await SCScreenshotManager.captureScreenshot(rect: displayRect, configuration: config)
        } catch {
            throw CaptureError.failed(error.localizedDescription)
        }
        guard let image = output.sdrImage ?? output.hdrImage else { throw CaptureError.empty }
        guard image.width > 1, image.height > 1 else { throw CaptureError.empty }

        if ProcessInfo.processInfo.environment["MARKSHOT_DEBUG"] == "1" {
            fputs(
                "capture cocoa=\(rect.debugDescription) display=\(displayRect.debugDescription) image=\(image.width)x\(image.height)\n",
                stderr
            )
        }
        return Shot(image: image, logicalSize: rect.size)
    }
}
