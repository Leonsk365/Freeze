import AppKit
import CoreGraphics

public struct DetectedWindow: Equatable {
    public let frameInView: CGRect
    public let ownerName: String
    public let windowID: CGWindowID

    public init(frameInView: CGRect, ownerName: String, windowID: CGWindowID) {
        self.frameInView = frameInView
        self.ownerName = ownerName
        self.windowID = windowID
    }
}

/// Probes visible on-screen windows in front-to-back order for WeChat-style window snapping.
public final class WindowDetector {
    public private(set) var windows: [DetectedWindow] = []

    public init(windows: [DetectedWindow] = []) {
        self.windows = windows
    }

    /// Converts a CoreGraphics global top-left window rect into view-local AppKit coordinates.
    public static func cgRectToViewRect(
        cgRect: CGRect,
        primaryScreenHeight: CGFloat,
        targetScreenFrame: CGRect
    ) -> CGRect {
        let appKitY = primaryScreenHeight - cgRect.origin.y - cgRect.height
        let appKitRect = CGRect(
            x: cgRect.origin.x,
            y: appKitY,
            width: cgRect.width,
            height: cgRect.height
        )
        let clipped = appKitRect.intersection(targetScreenFrame)
        guard !clipped.isNull, !clipped.isEmpty else { return .zero }
        return CGRect(
            x: clipped.origin.x - targetScreenFrame.origin.x,
            y: clipped.origin.y - targetScreenFrame.origin.y,
            width: clipped.width,
            height: clipped.height
        )
    }

    /// Captures visible layer-0 windows on `screen`, excluding our own process.
    public static func captureVisibleWindows(
        for screen: NSScreen,
        excludingPID: pid_t = NSRunningApplication.current.processIdentifier
    ) -> [DetectedWindow] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let targetFrame = screen.frame

        var result: [DetectedWindow] = []
        for info in list {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  pid != excludingPID else {
                continue
            }
            if let layer = info[kCGWindowLayer as String] as? Int, layer != 0 {
                continue
            }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }

            let viewRect = cgRectToViewRect(
                cgRect: cgRect,
                primaryScreenHeight: primaryHeight,
                targetScreenFrame: targetFrame
            )
            guard viewRect.width >= 20, viewRect.height >= 20 else {
                continue
            }

            let owner = (info[kCGWindowOwnerName as String] as? String) ?? ""
            let windowID = (info[kCGWindowNumber as String] as? CGWindowID) ?? 0
            result.append(DetectedWindow(frameInView: viewRect, ownerName: owner, windowID: windowID))
        }
        return result
    }

    /// Returns the topmost window containing `point` in view-local coordinates.
    public func window(at point: CGPoint) -> DetectedWindow? {
        windows.first(where: { $0.frameInView.contains(point) })
    }
}
