import AppKit
import CoreGraphics
import CoreImage

/// Renders vector annotations, mosaic strokes, emoji stamps, and text for both live preview and Retina export.
public final class AnnotationRenderer {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var cachedPixelateImage: CGImage?
    private var cachedBlurImage: CGImage?
    private var cachedSourceID: ObjectIdentifier?

    public init() {}

    public func clearCaches() {
        cachedPixelateImage = nil
        cachedBlurImage = nil
        cachedSourceID = nil
    }

    /// Draws all annotations in AppKit view coordinates (origin bottom-left).
    public func draw(
        annotations: [AnnotationItem],
        in ctx: CGContext,
        viewBounds: CGRect,
        sourceImage: CGImage,
        scale: CGFloat
    ) {
        for item in annotations {
            switch item {
            case let .rectangle(_, rect, color, lineWidth):
                drawRectangle(rect, color: color, lineWidth: lineWidth, in: ctx)

            case let .ellipse(_, rect, color, lineWidth):
                drawEllipse(rect, color: color, lineWidth: lineWidth, in: ctx)

            case let .arrow(_, start, end, color, lineWidth):
                drawArrow(from: start, to: end, color: color, lineWidth: lineWidth, in: ctx)

            case let .brush(_, points, color, lineWidth):
                drawBrush(points: points, color: color, lineWidth: lineWidth, in: ctx)

            case let .mosaic(_, points, lineWidth, style):
                drawMosaic(
                    points: points,
                    lineWidth: lineWidth,
                    style: style,
                    in: ctx,
                    viewBounds: viewBounds,
                    sourceImage: sourceImage,
                    scale: scale
                )

            case let .text(_, origin, text, color, fontSize):
                drawText(text, at: origin, color: color, fontSize: fontSize, in: ctx)

            case let .emoji(_, center, emoji, size):
                drawEmoji(emoji, centeredAt: center, size: size, in: ctx)
            }
        }
    }

    /// Crops the selected region from `sourceImage` at native Retina pixel resolution and composites annotations.
    public func renderCroppedImage(
        selectionRect: CGRect,
        viewBounds: CGRect,
        sourceImage: CGImage,
        scale: CGFloat,
        annotations: [AnnotationItem]
    ) -> CGImage? {
        let pxW = max(1, Int(round(selectionRect.width * scale)))
        let pxH = max(1, Int(round(selectionRect.height * scale)))

        // Convert bottom-left AppKit selectionRect to top-left CGImage pixel crop coordinates.
        let cropX = max(0, Int(round(selectionRect.minX * scale)))
        let cropY = max(0, Int(round((viewBounds.height - selectionRect.maxY) * scale)))
        let clampedW = min(pxW, max(1, sourceImage.width - cropX))
        let clampedH = min(pxH, max(1, sourceImage.height - cropY))
        let cropRect = CGRect(x: cropX, y: cropY, width: clampedW, height: clampedH)

        guard let croppedBase = sourceImage.cropping(to: cropRect) else {
            return nil
        }

        let colorSpace = sourceImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.draw(croppedBase, in: CGRect(x: 0, y: 0, width: pxW, height: pxH))

        if !annotations.isEmpty {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: 0, width: pxW, height: pxH))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -selectionRect.minX, y: -selectionRect.minY)
            draw(
                annotations: annotations,
                in: ctx,
                viewBounds: viewBounds,
                sourceImage: sourceImage,
                scale: scale
            )
            ctx.restoreGState()
        }

        return ctx.makeImage()
    }

    // MARK: - Primitive Renderers

    private func drawRectangle(_ rect: CGRect, color: NSColor, lineWidth: CGFloat, in ctx: CGContext) {
        let normalized = rect.standardized
        guard normalized.width >= 1 || normalized.height >= 1 else { return }
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineJoin(.round)
        ctx.stroke(normalized)
        ctx.restoreGState()
    }

    private func drawEllipse(_ rect: CGRect, color: NSColor, lineWidth: CGFloat, in ctx: CGContext) {
        let normalized = rect.standardized
        guard normalized.width >= 1 || normalized.height >= 1 else { return }
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.strokeEllipse(in: normalized)
        ctx.restoreGState()
    }

    /// Draws a WeChat-style solid tapered polygon arrow from `start` to `end`.
    private func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor, lineWidth: CGFloat, in ctx: CGContext) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let dist = hypot(dx, dy)
        guard dist >= 4 else { return }

        let ux = dx / dist
        let uy = dy / dist
        let px = -uy
        let py = ux

        let headLength = min(dist * 0.45, max(lineWidth * 3.6, min(lineWidth * 5.6, dist * 0.30)))
        let headHalfWidth = headLength * 0.46
        let neckHalfWidth = max(1.2, lineWidth * 0.56)
        let tailHalfWidth = max(0.7, lineWidth * 0.22)

        let neckBase = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)
        let wingInset = headLength * 0.14
        let wingBase = CGPoint(x: end.x - ux * (headLength - wingInset), y: end.y - uy * (headLength - wingInset))

        let pTailLeft = CGPoint(x: start.x + px * tailHalfWidth, y: start.y + py * tailHalfWidth)
        let pTailRight = CGPoint(x: start.x - px * tailHalfWidth, y: start.y - py * tailHalfWidth)
        let pNeckLeft = CGPoint(x: neckBase.x + px * neckHalfWidth, y: neckBase.y + py * neckHalfWidth)
        let pNeckRight = CGPoint(x: neckBase.x - px * neckHalfWidth, y: neckBase.y - py * neckHalfWidth)
        let pWingLeft = CGPoint(x: wingBase.x + px * headHalfWidth, y: wingBase.y + py * headHalfWidth)
        let pWingRight = CGPoint(x: wingBase.x - px * headHalfWidth, y: wingBase.y - py * headHalfWidth)

        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.beginPath()
        ctx.move(to: pTailLeft)
        ctx.addLine(to: pNeckLeft)
        ctx.addLine(to: pWingLeft)
        ctx.addLine(to: end)
        ctx.addLine(to: pWingRight)
        ctx.addLine(to: pNeckRight)
        ctx.addLine(to: pTailRight)
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func buildSmoothPath(points: [CGPoint]) -> CGPath? {
        guard let first = points.first else { return nil }
        let path = CGMutablePath()
        path.move(to: first)

        if points.count == 1 {
            path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y + 0.1))
        } else if points.count == 2 {
            path.addLine(to: points[1])
        } else {
            for i in 1..<(points.count - 1) {
                let mid = CGPoint(
                    x: (points[i].x + points[i + 1].x) * 0.5,
                    y: (points[i].y + points[i + 1].y) * 0.5
                )
                path.addQuadCurve(to: mid, control: points[i])
            }
            path.addLine(to: points[points.count - 1])
        }
        return path
    }

    private func drawBrush(points: [CGPoint], color: NSColor, lineWidth: CGFloat, in ctx: CGContext) {
        guard let path = buildSmoothPath(points: points) else { return }
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawMosaic(
        points: [CGPoint],
        lineWidth: CGFloat,
        style: MosaicStyle,
        in ctx: CGContext,
        viewBounds: CGRect,
        sourceImage: CGImage,
        scale: CGFloat
    ) {
        guard let path = buildSmoothPath(points: points),
              let filteredImage = mosaicFilteredImage(for: sourceImage, scale: scale, style: style) else {
            return
        }

        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()

        ctx.setBlendMode(.sourceIn)
        ctx.draw(filteredImage, in: viewBounds)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    private func drawText(_ text: String, at origin: CGPoint, color: NSColor, fontSize: CGFloat, in ctx: CGContext) {
        guard !text.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
            .foregroundColor: color
        ]
        let attributed = NSAttributedString(string: text, attributes: attrs)
        let bounding = attributed.boundingRect(
            with: NSSize(width: 2400, height: 2400),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let drawRect = CGRect(
            x: origin.x,
            y: origin.y,
            width: ceil(bounding.width) + 4,
            height: ceil(bounding.height) + 4
        )

        ctx.saveGState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        attributed.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    private func drawEmoji(_ emoji: String, centeredAt center: CGPoint, size: CGFloat, in ctx: CGContext) {
        guard !emoji.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size)
        ]
        let attributed = NSAttributedString(string: emoji, attributes: attrs)
        let strSize = attributed.size()
        let drawOrigin = CGPoint(
            x: center.x - strSize.width * 0.5,
            y: center.y - strSize.height * 0.5
        )

        ctx.saveGState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        attributed.draw(at: drawOrigin)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    // MARK: - Cached Mosaic Filter Generation

    private func mosaicFilteredImage(for sourceImage: CGImage, scale: CGFloat, style: MosaicStyle) -> CGImage? {
        let sourceID = ObjectIdentifier(sourceImage)
        if cachedSourceID != sourceID {
            cachedPixelateImage = nil
            cachedBlurImage = nil
            cachedSourceID = sourceID
        }

        switch style {
        case .pixelate:
            if let cachedPixelateImage { return cachedPixelateImage }
            let ciImage = CIImage(cgImage: sourceImage)
            let filter = CIFilter(name: "CIPixellate")
            filter?.setValue(ciImage.clampedToExtent(), forKey: kCIInputImageKey)
            filter?.setValue(max(12.0, 10.0 * scale), forKey: kCIInputScaleKey)
            filter?.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
            guard let output = filter?.outputImage?.cropped(to: ciImage.extent),
                  let cgOut = ciContext.createCGImage(output, from: ciImage.extent) else {
                return nil
            }
            cachedPixelateImage = cgOut
            return cgOut

        case .blur:
            if let cachedBlurImage { return cachedBlurImage }
            let ciImage = CIImage(cgImage: sourceImage)
            let filter = CIFilter(name: "CIGaussianBlur")
            filter?.setValue(ciImage.clampedToExtent(), forKey: kCIInputImageKey)
            filter?.setValue(max(10.0, 9.0 * scale), forKey: kCIInputRadiusKey)
            guard let output = filter?.outputImage?.cropped(to: ciImage.extent),
                  let cgOut = ciContext.createCGImage(output, from: ciImage.extent) else {
                return nil
            }
            cachedBlurImage = cgOut
            return cgOut
        }
    }
}
