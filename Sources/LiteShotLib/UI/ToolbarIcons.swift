import AppKit

public enum ToolbarIconKind {
    case rectangle
    case ellipse
    case emoji
    case arrow
    case brush
    case mosaic
    case text
    case undo
    case save
    case pin
    case cancel
    case confirm
}

/// Programmatic crisp vector icons matching the WeChat screenshot toolbar aesthetics.
public enum ToolbarIcons {
    public static func menuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineWidth(1.65)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            func p(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
                CGPoint(x: nx * 18.0, y: ny * 18.0)
            }

            // Left tilted oval handle
            ctx.saveGState()
            ctx.translateBy(x: 0.345 * 18.0, y: 0.285 * 18.0)
            ctx.rotate(by: -26.0 * .pi / 180.0)
            ctx.strokeEllipse(in: CGRect(x: -0.105 * 18.0, y: -0.155 * 18.0, width: 0.21 * 18.0, height: 0.31 * 18.0))
            ctx.restoreGState()

            // Right tilted oval handle
            ctx.saveGState()
            ctx.translateBy(x: 0.655 * 18.0, y: 0.285 * 18.0)
            ctx.rotate(by: 26.0 * .pi / 180.0)
            ctx.strokeEllipse(in: CGRect(x: -0.105 * 18.0, y: -0.155 * 18.0, width: 0.21 * 18.0, height: 0.31 * 18.0))
            ctx.restoreGState()

            // Continuous left blade (right handle -> pivot -> top-left)
            ctx.beginPath()
            ctx.move(to: p(0.575, 0.425))
            ctx.addLine(to: p(0.355, 0.845))
            ctx.strokePath()

            // Right blade with subtle overlap gap above pivot (left handle -> pivot, gap -> top-right)
            ctx.beginPath()
            ctx.move(to: p(0.425, 0.425))
            ctx.addLine(to: p(0.505, 0.560))
            ctx.move(to: p(0.575, 0.690))
            ctx.addLine(to: p(0.645, 0.845))
            ctx.strokePath()

            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    public static func icon(for kind: ToolbarIconKind, color: NSColor) -> NSImage {
        let size = NSSize(width: 20, height: 20)
        let image = NSImage(size: size, flipped: false) { _ in
            color.setStroke()
            color.setFill()

            switch kind {
            case .rectangle:
                let rect = NSBezierPath(roundedRect: NSRect(x: 3.5, y: 3.5, width: 13, height: 13), xRadius: 1.5, yRadius: 1.5)
                rect.lineWidth = 1.45
                rect.stroke()

            case .ellipse:
                let circle = NSBezierPath(ovalIn: NSRect(x: 3.5, y: 3.5, width: 13, height: 13))
                circle.lineWidth = 1.45
                circle.stroke()

            case .emoji:
                let face = NSBezierPath(ovalIn: NSRect(x: 3.2, y: 3.2, width: 13.6, height: 13.6))
                face.lineWidth = 1.4
                face.stroke()

                let leftEye = NSBezierPath(ovalIn: NSRect(x: 7.0, y: 11.1, width: 1.7, height: 1.7))
                leftEye.fill()
                let rightEye = NSBezierPath(ovalIn: NSRect(x: 11.3, y: 11.1, width: 1.7, height: 1.7))
                rightEye.fill()

                let smile = NSBezierPath()
                smile.lineWidth = 1.35
                smile.lineCapStyle = .round
                smile.appendArc(withCenter: CGPoint(x: 10, y: 9.4), radius: 3.4, startAngle: 205, endAngle: 335, clockwise: false)
                smile.stroke()

            case .arrow:
                let path = NSBezierPath()
                path.lineWidth = 1.5
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: CGPoint(x: 4.5, y: 4.5))
                path.line(to: CGPoint(x: 15.2, y: 15.2))
                path.move(to: CGPoint(x: 9.2, y: 15.2))
                path.line(to: CGPoint(x: 15.2, y: 15.2))
                path.line(to: CGPoint(x: 15.2, y: 9.2))
                path.stroke()

            case .brush:
                let path = NSBezierPath()
                path.lineWidth = 1.4
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                // Diagonal pencil body
                path.move(to: CGPoint(x: 4.2, y: 4.2))
                path.line(to: CGPoint(x: 5.2, y: 7.8))
                path.line(to: CGPoint(x: 13.8, y: 16.4))
                path.line(to: CGPoint(x: 16.4, y: 13.8))
                path.line(to: CGPoint(x: 7.8, y: 5.2))
                path.close()
                path.stroke()

                let collar = NSBezierPath()
                collar.lineWidth = 1.25
                collar.move(to: CGPoint(x: 12.1, y: 14.7))
                collar.line(to: CGPoint(x: 14.7, y: 12.1))
                collar.stroke()

            case .mosaic:
                let outer = NSBezierPath(roundedRect: NSRect(x: 3.5, y: 3.5, width: 13, height: 13), xRadius: 1.8, yRadius: 1.8)
                outer.lineWidth = 1.35
                outer.stroke()

                // 4x4 checkerboard inside
                let cell: CGFloat = 2.6
                let origin: CGFloat = 4.8
                for row in 0..<4 {
                    for col in 0..<4 where (row + col) % 2 == 0 {
                        let r = NSRect(
                            x: origin + CGFloat(col) * cell,
                            y: origin + CGFloat(row) * cell,
                            width: cell,
                            height: cell
                        )
                        NSBezierPath(rect: r).fill()
                    }
                }

            case .text:
                let box = NSBezierPath(roundedRect: NSRect(x: 3.5, y: 3.5, width: 13, height: 13), xRadius: 1.8, yRadius: 1.8)
                box.lineWidth = 1.35
                box.stroke()

                let tPath = NSBezierPath()
                tPath.lineWidth = 1.5
                tPath.lineCapStyle = .round
                tPath.move(to: CGPoint(x: 6.7, y: 13.2))
                tPath.line(to: CGPoint(x: 13.3, y: 13.2))
                tPath.move(to: CGPoint(x: 10.0, y: 13.2))
                tPath.line(to: CGPoint(x: 10.0, y: 6.8))
                tPath.stroke()

            case .undo:
                let path = NSBezierPath()
                path.lineWidth = 1.45
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                // Curved return arrow
                path.move(to: CGPoint(x: 5.2, y: 12.2))
                path.line(to: CGPoint(x: 12.2, y: 12.2))
                path.curve(
                    to: CGPoint(x: 12.2, y: 5.4),
                    controlPoint1: CGPoint(x: 16.0, y: 12.2),
                    controlPoint2: CGPoint(x: 16.0, y: 5.4)
                )
                path.line(to: CGPoint(x: 7.0, y: 5.4))
                path.stroke()

                let head = NSBezierPath()
                head.lineWidth = 1.45
                head.lineCapStyle = .round
                head.lineJoinStyle = .round
                head.move(to: CGPoint(x: 7.8, y: 14.8))
                head.line(to: CGPoint(x: 5.0, y: 12.2))
                head.line(to: CGPoint(x: 7.8, y: 9.6))
                head.stroke()

            case .save:
                let tray = NSBezierPath()
                tray.lineWidth = 1.45
                tray.lineCapStyle = .round
                tray.lineJoinStyle = .round
                tray.move(to: CGPoint(x: 4.0, y: 8.5))
                tray.line(to: CGPoint(x: 4.0, y: 4.5))
                tray.line(to: CGPoint(x: 16.0, y: 4.5))
                tray.line(to: CGPoint(x: 16.0, y: 8.5))
                tray.stroke()

                let arrow = NSBezierPath()
                arrow.lineWidth = 1.45
                arrow.lineCapStyle = .round
                arrow.lineJoinStyle = .round
                arrow.move(to: CGPoint(x: 10.0, y: 15.8))
                arrow.line(to: CGPoint(x: 10.0, y: 7.5))
                arrow.move(to: CGPoint(x: 6.8, y: 10.6))
                arrow.line(to: CGPoint(x: 10.0, y: 7.4))
                arrow.line(to: CGPoint(x: 13.2, y: 10.6))
                arrow.stroke()

            case .pin:
                let path = NSBezierPath()
                path.lineWidth = 1.4
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                // Angled thumbtack
                path.move(to: CGPoint(x: 11.2, y: 16.2))
                path.line(to: CGPoint(x: 16.2, y: 11.2))
                path.move(to: CGPoint(x: 12.0, y: 15.4))
                path.line(to: CGPoint(x: 8.7, y: 12.1))
                path.move(to: CGPoint(x: 15.4, y: 12.0))
                path.line(to: CGPoint(x: 12.1, y: 8.7))
                path.move(to: CGPoint(x: 6.4, y: 11.8))
                path.line(to: CGPoint(x: 11.8, y: 6.4))
                // Needle
                path.move(to: CGPoint(x: 9.1, y: 9.1))
                path.line(to: CGPoint(x: 4.2, y: 4.2))
                path.stroke()

            case .cancel:
                let xPath = NSBezierPath()
                xPath.lineWidth = 1.75
                xPath.lineCapStyle = .round
                xPath.move(to: CGPoint(x: 5.2, y: 5.2))
                xPath.line(to: CGPoint(x: 14.8, y: 14.8))
                xPath.move(to: CGPoint(x: 14.8, y: 5.2))
                xPath.line(to: CGPoint(x: 5.2, y: 14.8))
                xPath.stroke()

            case .confirm:
                let check = NSBezierPath()
                check.lineWidth = 1.9
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                check.move(to: CGPoint(x: 4.2, y: 9.8))
                check.line(to: CGPoint(x: 8.3, y: 5.7))
                check.line(to: CGPoint(x: 15.8, y: 14.2))
                check.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}
