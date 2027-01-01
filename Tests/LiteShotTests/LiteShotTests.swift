import AppKit
import Carbon
import XCTest
@testable import LiteShotLib

final class LiteShotTests: XCTestCase {
    func testWindowDetectorCoordinateConversion() {
        // Primary screen: 1440 x 900. Window in CG coords (top-left origin): x=100, y=50, w=400, h=300.
        // In AppKit coords (bottom-left origin): y = 900 - 50 - 300 = 550.
        let primaryScreen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let cgRect = CGRect(x: 100, y: 50, width: 400, height: 300)

        let viewRect = WindowDetector.cgRectToViewRect(
            cgRect: cgRect,
            primaryScreenHeight: 900,
            targetScreenFrame: primaryScreen
        )
        XCTAssertEqual(viewRect, CGRect(x: 100, y: 550, width: 400, height: 300))
    }

    func testWindowDetectorClipsToScreenBounds() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let cgRect = CGRect(x: -40, y: 100, width: 300, height: 200)
        let viewRect = WindowDetector.cgRectToViewRect(
            cgRect: cgRect,
            primaryScreenHeight: 800,
            targetScreenFrame: screenFrame
        )
        XCTAssertEqual(viewRect, CGRect(x: 0, y: 500, width: 260, height: 200))
    }

    func testHotKeyConfigFormattingAndPersistence() {
        let suite = UserDefaults(suiteName: "com.kiu.liteshot.tests.\(UUID().uuidString)")!
        let custom = HotKeyConfig(
            keyCode: UInt32(kVK_ANSI_S),
            carbonModifiers: UInt32(cmdKey | shiftKey)
        )
        XCTAssertEqual(custom.displayString, "⇧⌘S")

        HotKeyManager.saveConfig(custom, to: suite)
        let loaded = HotKeyManager.loadConfig(from: suite)
        XCTAssertEqual(loaded, custom)

        let def = HotKeyConfig.defaultConfig
        XCTAssertTrue(def.useFnModifier)
        XCTAssertEqual(def.displayString, "Fn⌘A")
        XCTAssertTrue(def.matches(cgEventFlags: [.maskSecondaryFn, .maskCommand], keyCode: Int64(kVK_ANSI_A)))
        XCTAssertFalse(def.matches(cgEventFlags: [.maskCommand], keyCode: Int64(kVK_ANSI_A)))
        XCTAssertFalse(def.matches(cgEventFlags: [.maskSecondaryFn, .maskCommand, .maskShift], keyCode: Int64(kVK_ANSI_A)))
    }

    @MainActor
    func testCaptureOverlayWindowInstantiationAndCleanup() throws {
        guard let screen = NSScreen.screens.first else {
            return
        }
        _ = NSApplication.shared
        let image = try makeSyntheticStripedImage(width: 400, height: 300, rowOffset: 0)
        let captured = CapturedScreen(
            image: image,
            screen: screen,
            displayID: ScreenCaptureService.displayID(for: screen) ?? 0,
            scaleFactor: screen.backingScaleFactor,
            frame: CGRect(x: 0, y: 0, width: 400, height: 300)
        )
        let overlay = CaptureOverlayWindow(capturedScreen: captured, windows: [])
        XCTAssertEqual(overlay.frame, CGRect(x: 0, y: 0, width: 400, height: 300))
        overlay.dismissAndCleanup()
    }

    func testAnnotationRendererRetinaCropAndAllPrimitives() throws {
        // 400x300 logical view on 2x Retina -> 800x600 source image
        let viewBounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let scale: CGFloat = 2.0
        let sourceImage = try makeSyntheticStripedImage(width: 800, height: 600, rowOffset: 0)

        let selection = CGRect(x: 50, y: 40, width: 200, height: 120)
        let annotations: [AnnotationItem] = [
            .rectangle(rect: CGRect(x: 60, y: 50, width: 80, height: 40), color: .systemRed, lineWidth: 3),
            .ellipse(rect: CGRect(x: 150, y: 55, width: 60, height: 50), color: .systemBlue, lineWidth: 3),
            .arrow(start: CGPoint(x: 70, y: 120), end: CGPoint(x: 190, y: 140), color: .systemGreen, lineWidth: 4),
            .brush(points: [CGPoint(x: 65, y: 70), CGPoint(x: 95, y: 90), CGPoint(x: 130, y: 80)], color: .systemYellow, lineWidth: 4),
            .mosaic(points: [CGPoint(x: 120, y: 100), CGPoint(x: 170, y: 110)], lineWidth: 20, style: .pixelate),
            .mosaic(points: [CGPoint(x: 100, y: 60), CGPoint(x: 140, y: 65)], lineWidth: 18, style: .blur),
            .text(origin: CGPoint(x: 80, y: 100), text: "测试标注 ABC", color: .white, fontSize: 18),
            .emoji(center: CGPoint(x: 210, y: 90), emoji: "🔥", size: 32)
        ]

        let renderer = AnnotationRenderer()
        let output = renderer.renderCroppedImage(
            selectionRect: selection,
            viewBounds: viewBounds,
            sourceImage: sourceImage,
            scale: scale,
            annotations: annotations
        )

        let rendered = try XCTUnwrap(output)
        XCTAssertEqual(rendered.width, 400)
        XCTAssertEqual(rendered.height, 240)
    }

    func testMosaicCacheIsSelectionBoundedAndReleased() throws {
        let viewBounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let scale: CGFloat = 2.0
        let sourceImage = try makeSyntheticStripedImage(width: 800, height: 600, rowOffset: 0)
        let selection = CGRect(x: 40, y: 40, width: 20, height: 20)
        let renderer = AnnotationRenderer()

        for style in [MosaicStyle.pixelate, .blur] {
            let output = renderer.renderCroppedImage(
                selectionRect: selection,
                viewBounds: viewBounds,
                sourceImage: sourceImage,
                scale: scale,
                annotations: [
                    .mosaic(
                        points: [CGPoint(x: 45, y: 45), CGPoint(x: 55, y: 55)],
                        lineWidth: 16,
                        style: style
                    )
                ]
            )
            XCTAssertNotNil(output)
            XCTAssertGreaterThan(renderer.cachedMosaicPixelCount, 0)
            XCTAssertLessThan(
                renderer.cachedMosaicPixelCount,
                sourceImage.width * sourceImage.height / 4,
                "马赛克缓存不应扩张为全屏图像"
            )
        }

        renderer.clearCaches()
        XCTAssertEqual(renderer.cachedMosaicPixelCount, 0)
    }

    @MainActor
    func testPinWindowNativeResizableConfiguration() throws {
        _ = NSApplication.shared
        let image = try makeSyntheticStripedImage(width: 800, height: 400, rowOffset: 0)
        let pin = PinWindow(
            image: image,
            screenRect: CGRect(x: 100, y: 200, width: 400, height: 200),
            scale: 2.0,
            onSaveRequest: { _ in },
            onCopyRequest: { _, _ in }
        )

        XCTAssertTrue(pin.styleMask.contains(.resizable))
        XCTAssertTrue(pin.styleMask.contains(.fullSizeContentView))
        XCTAssertTrue(pin.isMovableByWindowBackground)
        XCTAssertEqual(pin.contentAspectRatio, NSSize(width: 400, height: 200))
        XCTAssertEqual(pin.level, .floating)
        XCTAssertTrue(pin.isPinnedOnTop)

        pin.togglePinnedOnTop()
        XCTAssertFalse(pin.isPinnedOnTop)
        XCTAssertEqual(pin.level, .normal)

        pin.togglePinnedOnTop()
        XCTAssertTrue(pin.isPinnedOnTop)
        XCTAssertEqual(pin.level, .floating)

        pin.performCloseCleanup()
    }

    // MARK: - Helpers

    /// Creates a deterministic non-repeating striped & patterned test image shifted vertically by `rowOffset`.
    private func makeSyntheticStripedImage(width: Int, height: Int, rowOffset: Int) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let worldY = y + rowOffset
            // Non-periodic row intensity + horizontal bars every ~17/29 rows so vertical shift is unique
            let r = UInt8((worldY * 7 + (worldY / 13) * 43) % 230)
            let g = UInt8((worldY * 11 + (worldY / 19) * 31) % 230)
            let b = UInt8((worldY * 3 + (worldY / 23) * 53) % 230)
            let hasMarker = (worldY % 24) < 6
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let stripe = hasMarker && (x > 20 && x < width - 40) ? ((x / 12) % 2 == 0 ? 30 : 210) : 0
                bytes[idx] = hasMarker ? UInt8(truncatingIfNeeded: Int(r) ^ stripe) : r
                bytes[idx + 1] = hasMarker ? UInt8(truncatingIfNeeded: Int(g) ^ stripe) : g
                bytes[idx + 2] = b
                bytes[idx + 3] = 255
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        return try XCTUnwrap(CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ))
    }
}
