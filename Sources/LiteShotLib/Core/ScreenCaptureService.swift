import AppKit
import CoreGraphics
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

public struct CapturedScreen {
    public let image: CGImage
    public let screen: NSScreen
    public let displayID: CGDirectDisplayID
    public let scaleFactor: CGFloat
    public let frame: CGRect
}

public enum ScreenCaptureError: LocalizedError {
    case noDisplayFound
    case permissionDenied
    case encodeFailed

    public var errorDescription: String? {
        switch self {
        case .noDisplayFound:
            return "未找到可用的显示器。"
        case .permissionDenied:
            return "请在“系统设置 -> 隐私与安全性 -> 屏幕录制”中允许 Freeze 访问屏幕。"
        case .encodeFailed:
            return "生成 PNG 图像数据失败。"
        }
    }
}

/// Captures full-screen Retina snapshots using ScreenCaptureKit and exports PNG / Pasteboard output.
public enum ScreenCaptureService {
    public static func hasScreenCapturePermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestScreenCapturePermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    public static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Returns the screen currently under the mouse cursor, falling back to main or first screen.
    public static func screenUnderCursor() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        if let hit = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            return hit
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    public static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Captures the full display under the cursor at native Retina pixel resolution via SCScreenshotManager.
    public static func captureScreenUnderCursor() async throws -> CapturedScreen {
        guard let screen = screenUnderCursor(),
              let displayID = displayID(for: screen) else {
            throw ScreenCaptureError.noDisplayFound
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw ScreenCaptureError.permissionDenied
        }

        guard let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenCaptureError.noDisplayFound
        }

        let currentPID = NSRunningApplication.current.processIdentifier
        let excludedApps = content.applications.filter { $0.processID == currentPID }
        let filter = SCContentFilter(
            display: scDisplay,
            excludingApplications: excludedApps,
            exceptingWindows: []
        )

        let scale = screen.backingScaleFactor
        let pixelWidth = max(1, Int(round(screen.frame.width * scale)))
        let pixelHeight = max(1, Int(round(screen.frame.height * scale)))
        let config = SCStreamConfiguration()
        config.width = pixelWidth
        config.height = pixelHeight
        config.sourceRect = CGRect(x: 0, y: 0, width: screen.frame.width, height: screen.frame.height)
        config.destinationRect = CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight))
        config.scalesToFit = false
        config.preservesAspectRatio = true
        config.captureResolution = .best
        config.capturesAudio = false
        config.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return CapturedScreen(
            image: image,
            screen: screen,
            displayID: displayID,
            scaleFactor: scale,
            frame: screen.frame
        )
    }

    /// Encodes a CGImage to lossless PNG bytes.
    public static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard let CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }

    /// Saves a CGImage as a lossless PNG file at `url`.
    public static func savePNG(_ image: CGImage, to url: URL) throws {
        guard let data = encodePNG(image) else {
            throw ScreenCaptureError.encodeFailed
        }
        try data.write(to: url, options: .atomic)
    }

    /// Copies the image to the system pasteboard with both PNG data and logical Retina NSImage sizing.
    public static func copyToClipboard(_ image: CGImage, scale: CGFloat) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        let logicalSize = NSSize(
            width: CGFloat(image.width) / max(1.0, scale),
            height: CGFloat(image.height) / max(1.0, scale)
        )
        let nsImage = NSImage(cgImage: image, size: logicalSize)

        let item = NSPasteboardItem()
        if let pngData = encodePNG(image) {
            item.setData(pngData, forType: .png)
        }
        if let tiffData = nsImage.tiffRepresentation {
            item.setData(tiffData, forType: .tiff)
        }
        pasteboard.writeObjects([item])
    }
}
