import AppKit

public enum AnnotationTool: CaseIterable, Equatable {
    case rectangle
    case ellipse
    case emoji
    case arrow
    case brush
    case mosaic
    case text
}

public enum MosaicStyle: String, Equatable {
    case pixelate
    case blur
}

public struct PaletteColor: Equatable {
    public let name: String
    public let hex: String
    public let color: NSColor

    /// WeChat-style 6-color annotation palette.
    public static let wechatPalette: [PaletteColor] = [
        PaletteColor(name: "红", hex: "#FA5151", color: NSColor(srgbRed: 0.980, green: 0.318, blue: 0.318, alpha: 1)),
        PaletteColor(name: "黄", hex: "#FFC300", color: NSColor(srgbRed: 1.000, green: 0.765, blue: 0.000, alpha: 1)),
        PaletteColor(name: "绿", hex: "#07C160", color: NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 1)),
        PaletteColor(name: "蓝", hex: "#10AEFF", color: NSColor(srgbRed: 0.063, green: 0.682, blue: 1.000, alpha: 1)),
        PaletteColor(name: "黑", hex: "#222222", color: NSColor(srgbRed: 0.133, green: 0.133, blue: 0.133, alpha: 1)),
        PaletteColor(name: "白", hex: "#FFFFFF", color: NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1))
    ]
}

public enum AnnotationPresets {
    public static let strokeWidths: [CGFloat] = [2.5, 4.5, 7.0]
    public static let mosaicWidths: [CGFloat] = [16.0, 28.0, 44.0]
    public static let textFontSizes: [CGFloat] = [15.0, 21.0, 30.0]
    public static let emojiSizes: [CGFloat] = [28.0, 44.0, 64.0]

    public static let emojis: [String] = [
        "😀", "😂", "🥹", "😍", "🥳", "🤔", "😎", "😭",
        "👍", "👎", "👏", "🙏", "🤝", "✌️", "👌", "🫶",
        "❤️", "🔥", "✨", "🎉", "💯", "⚡️", "💡", "👀",
        "✅", "❌", "⚠️", "❓", "❗️", "📌", "🚀", "🎯"
    ]
}

public enum AnnotationItem {
    case rectangle(id: UUID = UUID(), rect: CGRect, color: NSColor, lineWidth: CGFloat)
    case ellipse(id: UUID = UUID(), rect: CGRect, color: NSColor, lineWidth: CGFloat)
    case arrow(id: UUID = UUID(), start: CGPoint, end: CGPoint, color: NSColor, lineWidth: CGFloat)
    case brush(id: UUID = UUID(), points: [CGPoint], color: NSColor, lineWidth: CGFloat)
    case mosaic(id: UUID = UUID(), points: [CGPoint], lineWidth: CGFloat, style: MosaicStyle)
    case text(id: UUID = UUID(), origin: CGPoint, text: String, color: NSColor, fontSize: CGFloat)
    case emoji(id: UUID = UUID(), center: CGPoint, emoji: String, size: CGFloat)

    public var id: UUID {
        switch self {
        case let .rectangle(id, _, _, _),
             let .ellipse(id, _, _, _),
             let .arrow(id, _, _, _, _),
             let .brush(id, _, _, _),
             let .mosaic(id, _, _, _),
             let .text(id, _, _, _, _),
             let .emoji(id, _, _, _):
            return id
        }
    }

    public var isMovableOverlayItem: Bool {
        switch self {
        case .text, .emoji:
            return true
        default:
            return false
        }
    }

    /// Bounding rect in view points for movable items (`.text` and `.emoji`).
    public func movableBounds() -> CGRect? {
        switch self {
        case let .text(_, origin, text, _, fontSize):
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .medium)
            ]
            let size = (text as NSString).boundingRect(
                with: NSSize(width: 2000, height: 2000),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs
            ).size
            let w = max(24, ceil(size.width) + 8)
            let h = max(fontSize + 6, ceil(size.height) + 4)
            return CGRect(x: origin.x - 4, y: origin.y - 2, width: w, height: h)

        case let .emoji(_, center, _, size):
            let side = size * 1.15
            return CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)

        default:
            return nil
        }
    }

    public func translated(by delta: CGSize) -> AnnotationItem {
        switch self {
        case let .text(id, origin, text, color, fontSize):
            return .text(
                id: id,
                origin: CGPoint(x: origin.x + delta.width, y: origin.y + delta.height),
                text: text,
                color: color,
                fontSize: fontSize
            )
        case let .emoji(id, center, emoji, size):
            return .emoji(
                id: id,
                center: CGPoint(x: center.x + delta.width, y: center.y + delta.height),
                emoji: emoji,
                size: size
            )
        default:
            return self
        }
    }
}

/// Shared tool & style state synchronized between FloatingToolbarView and SelectionCanvasView.
public final class AnnotationToolState {
    public var activeTool: AnnotationTool?
    public var selectedColor: NSColor = PaletteColor.wechatPalette[0].color
    public var strokeWidthIndex: Int = 1   // 0=thin, 1=medium, 2=thick
    public var mosaicWidthIndex: Int = 1   // 0=small, 1=medium, 2=large
    public var mosaicStyle: MosaicStyle = .pixelate
    public var textSizeIndex: Int = 1      // 0=small, 1=medium, 2=large
    public var emojiSizeIndex: Int = 1     // 0=small, 1=medium, 2=large
    public var selectedEmoji: String = "😀"

    public init() {}

    public var currentStrokeWidth: CGFloat {
        AnnotationPresets.strokeWidths[min(max(0, strokeWidthIndex), AnnotationPresets.strokeWidths.count - 1)]
    }

    public var currentMosaicWidth: CGFloat {
        AnnotationPresets.mosaicWidths[min(max(0, mosaicWidthIndex), AnnotationPresets.mosaicWidths.count - 1)]
    }

    public var currentTextFontSize: CGFloat {
        AnnotationPresets.textFontSizes[min(max(0, textSizeIndex), AnnotationPresets.textFontSizes.count - 1)]
    }

    public var currentEmojiSize: CGFloat {
        AnnotationPresets.emojiSizes[min(max(0, emojiSizeIndex), AnnotationPresets.emojiSizes.count - 1)]
    }
}
