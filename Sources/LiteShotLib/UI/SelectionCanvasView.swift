import AppKit
import CoreGraphics

public protocol SelectionCanvasDelegate: AnyObject {
    func selectionDidChange(_ selectionRect: CGRect, isInteractiveDragging: Bool)
    func selectionDidConfirm(finalImage: CGImage)
    func selectionDidRequestSave(finalImage: CGImage)
    func selectionDidRequestPin(finalImage: CGImage, selectionRect: CGRect)
    func selectionDidCancel()
    func selectionDidChangeAnnotationCount(_ count: Int)
    func selectionDidCopyColorHex(_ hex: String)
}

/// Full-screen interactive canvas for window snapping, selection editing, magnifier loupe, and annotations.
public final class SelectionCanvasView: NSView, FloatingToolbarDelegate {
    private enum Phase: Equatable {
        case idleHover
        case draggingSelection(anchor: CGPoint)
        case selected
    }

    private enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private enum DragOperation {
        case none
        case moveSelection(offset: CGPoint)
        case resizeSelection(handle: Handle)
        case drawShape(start: CGPoint, current: CGPoint)
        case drawStroke(points: [CGPoint])
        case moveAnnotation(index: Int, lastPoint: CGPoint)
    }

    public weak var canvasDelegate: SelectionCanvasDelegate?

    private var sourceImage: CGImage?
    private let scale: CGFloat
    private let windowDetector: WindowDetector
    private let renderer = AnnotationRenderer()
    public let toolState = AnnotationToolState()

    private var phase: Phase = .idleHover
    private var hoveredWindowRect: CGRect?
    public private(set) var selectionRect: CGRect = .zero
    private var mousePosition: CGPoint = .zero
    private var isMouseInside = false
    private var dragOperation: DragOperation = .none

    private var annotations: [AnnotationItem] = [] {
        didSet {
            canvasDelegate?.selectionDidChangeAnnotationCount(annotations.count)
        }
    }

    private var activeTextEditor: InlineTextEditorView?

    public init(
        frame: NSRect,
        sourceImage: CGImage,
        scale: CGFloat,
        windows: [DetectedWindow],
        initialMouseLocation: CGPoint = .zero
    ) {
        self.sourceImage = sourceImage
        self.scale = scale
        self.windowDetector = WindowDetector(windows: windows)
        super.init(frame: frame)
        wantsLayer = true
        layer?.isOpaque = false

        self.mousePosition = initialMouseLocation
        self.isMouseInside = bounds.contains(initialMouseLocation)
        if self.isMouseInside {
            self.hoveredWindowRect = windowDetector.window(at: initialMouseLocation)?.frameInView
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var acceptsFirstResponder: Bool { true }
    public override var isFlipped: Bool { false }

    public func cleanupResources() {
        removeTextEditor(commit: false)
        annotations.removeAll()
        dragOperation = .none
        hoveredWindowRect = nil
        renderer.clearCaches()
        sourceImage = nil
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    // MARK: - Mouse Events

    public override func mouseEntered(with event: NSEvent) {
        isMouseInside = true
        mousePosition = convert(event.locationInWindow, from: nil)
        updateHoverState()
    }

    public override func mouseExited(with event: NSEvent) {
        isMouseInside = false
        needsDisplay = true
    }

    public override func mouseMoved(with event: NSEvent) {
        isMouseInside = true
        mousePosition = convert(event.locationInWindow, from: nil)
        updateHoverState()
        updateCursor(at: mousePosition)
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        mousePosition = point

        // If an inline text editor is active, commit it when clicking outside it.
        if let editor = activeTextEditor {
            if !editor.frame.contains(point) {
                removeTextEditor(commit: true)
            } else {
                return
            }
        }

        switch phase {
        case .idleHover:
            phase = .draggingSelection(anchor: point)
            selectionRect = CGRect(origin: point, size: .zero)
            needsDisplay = true

        case .draggingSelection:
            break

        case .selected:
            // Double-click handling when no annotation tool is selected
            if event.clickCount == 2 && toolState.activeTool == nil {
                if let textIndex = hitTestMovableAnnotation(at: point),
                   case let .text(_, origin, text, color, fontSize) = annotations[textIndex] {
                    annotations.remove(at: textIndex)
                    openTextEditor(at: origin, initialText: text, color: color, fontSize: fontSize)
                    needsDisplay = true
                    return
                }
                if selectionRect.contains(point) {
                    confirmAndCopy()
                    return
                }
            }

            // 1. Check resize handles (only when no annotation tool is active, or always allow handle resize)
            if let handle = hitTestHandle(at: point) {
                dragOperation = .resizeSelection(handle: handle)
                return
            }

            // 2. Check active annotation tool
            if let tool = toolState.activeTool {
                guard selectionRect.contains(point) else {
                    // Clicking outside selection when tool active: commit nothing, allow re-selecting? Keep WeChat behavior: ignore or move.
                    return
                }
                switch tool {
                case .rectangle, .ellipse, .arrow:
                    dragOperation = .drawShape(start: point, current: point)
                case .brush, .mosaic:
                    dragOperation = .drawStroke(points: [point])
                case .emoji:
                    let item = AnnotationItem.emoji(
                        center: point,
                        emoji: toolState.selectedEmoji,
                        size: toolState.currentEmojiSize
                    )
                    annotations.append(item)
                    dragOperation = .moveAnnotation(index: annotations.count - 1, lastPoint: point)
                    needsDisplay = true
                case .text:
                    openTextEditor(
                        at: point,
                        initialText: "",
                        color: toolState.selectedColor,
                        fontSize: toolState.currentTextFontSize
                    )
                }
                return
            }

            // 3. No active tool: check movable text/emoji annotations first
            if let idx = hitTestMovableAnnotation(at: point) {
                dragOperation = .moveAnnotation(index: idx, lastPoint: point)
                return
            }

            // 4. Drag entire selection
            if selectionRect.contains(point) {
                let offset = CGPoint(x: point.x - selectionRect.origin.x, y: point.y - selectionRect.origin.y)
                dragOperation = .moveSelection(offset: offset)
            } else {
                // Click outside selection starts a fresh selection when no annotations exist
                if annotations.isEmpty {
                    phase = .draggingSelection(anchor: point)
                    selectionRect = CGRect(origin: point, size: .zero)
                    canvasDelegate?.selectionDidChange(.zero, isInteractiveDragging: true)
                    needsDisplay = true
                }
            }
        }
    }

    public override func mouseDragged(with event: NSEvent) {
        let point = clampToBounds(convert(event.locationInWindow, from: nil))
        mousePosition = point

        switch phase {
        case let .draggingSelection(anchor):
            let minX = min(anchor.x, point.x)
            let minY = min(anchor.y, point.y)
            let w = abs(point.x - anchor.x)
            let h = abs(point.y - anchor.y)
            selectionRect = CGRect(x: minX, y: minY, width: w, height: h)
            canvasDelegate?.selectionDidChange(selectionRect, isInteractiveDragging: true)
            needsDisplay = true

        case .selected:
            handleSelectedDrag(to: point, modifiers: event.modifierFlags)

        case .idleHover:
            break
        }
    }

    public override func mouseUp(with event: NSEvent) {
        let point = clampToBounds(convert(event.locationInWindow, from: nil))

        switch phase {
        case .draggingSelection:
            if selectionRect.width < 6 && selectionRect.height < 6 {
                // Single click -> snap to hovered window
                if let hovered = hoveredWindowRect, hovered.width >= 10, hovered.height >= 10 {
                    selectionRect = hovered
                    phase = .selected
                    canvasDelegate?.selectionDidChange(selectionRect, isInteractiveDragging: false)
                } else {
                    phase = .idleHover
                    selectionRect = .zero
                    canvasDelegate?.selectionDidChange(.zero, isInteractiveDragging: false)
                }
            } else {
                selectionRect = clampedRect(selectionRect)
                phase = .selected
                canvasDelegate?.selectionDidChange(selectionRect, isInteractiveDragging: false)
            }
            needsDisplay = true

        case .selected:
            finishSelectedDrag(at: point, modifiers: event.modifierFlags)

        case .idleHover:
            break
        }
    }

    public override func rightMouseDown(with event: NSEvent) {
        cancelCapture()
    }

    // MARK: - Keyboard Shortcuts

    public override func keyDown(with event: NSEvent) {
        if let editor = activeTextEditor, editor.textView.hasMarkedText() {
            super.keyDown(with: event)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if event.keyCode == 53 { // Esc
            if activeTextEditor != nil {
                removeTextEditor(commit: true)
                return
            }
            cancelCapture()
            return
        }

        if event.keyCode == 36 || event.keyCode == 76 { // Enter / Return
            if activeTextEditor == nil && phase == .selected && selectionRect.width >= 4 {
                confirmAndCopy()
                return
            }
        }

        if flags == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            if chars == "z" {
                undoLastAnnotation()
                return
            }
            if chars == "s" {
                requestSave()
                return
            }
        }

        if flags.isEmpty, let chars = event.charactersIgnoringModifiers?.lowercased(), chars == "c" {
            if case .idleHover = phase, let hex = colorHexUnderCursor() {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(hex, forType: .string)
                canvasDelegate?.selectionDidCopyColorHex(hex)
                return
            }
        }

        super.keyDown(with: event)
    }

    // MARK: - FloatingToolbarDelegate

    public func toolbarDidSelectTool(_ tool: AnnotationTool?) {
        removeTextEditor(commit: true)
        updateCursor(at: mousePosition)
        canvasDelegate?.selectionDidChange(selectionRect, isInteractiveDragging: false)
    }

    public func toolbarDidUpdateToolState() {
        if let editor = activeTextEditor {
            editor.updateStyle(
                color: toolState.selectedColor,
                fontSize: toolState.currentTextFontSize
            )
        }
    }

    public func toolbarDidRequestUndo() {
        undoLastAnnotation()
    }

    public func toolbarDidRequestSave() {
        requestSave()
    }

    public func toolbarDidRequestPin() {
        requestPin()
    }

    public func toolbarDidRequestCancel() {
        cancelCapture()
    }

    public func toolbarDidRequestConfirm() {
        confirmAndCopy()
    }

    // MARK: - Drawing

    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let sourceImage else { return }

        let activeRect: CGRect
        switch phase {
        case .idleHover:
            activeRect = hoveredWindowRect ?? .zero
        case .draggingSelection, .selected:
            activeRect = selectionRect
        }

        // 2. Darken outside activeRect using even-odd clipping path
        ctx.saveGState()
        ctx.setFillColor(NSColor(white: 0, alpha: 0.42).cgColor)
        if activeRect.width >= 2 && activeRect.height >= 2 {
            ctx.beginPath()
            ctx.addRect(bounds)
            ctx.addRect(activeRect)
            ctx.fillPath(using: .evenOdd)
        } else {
            ctx.fill(bounds)
        }
        ctx.restoreGState()

        // 3. Draw committed + in-progress annotations clipped to selectionRect
        if phase == .selected && selectionRect.width >= 2 && selectionRect.height >= 2 {
            var itemsToDraw = annotations
            if let previewItem = inProgressAnnotationItem() {
                itemsToDraw.append(previewItem)
            }
            if !itemsToDraw.isEmpty {
                ctx.saveGState()
                ctx.clip(to: selectionRect)
                renderer.draw(
                    annotations: itemsToDraw,
                    in: ctx,
                    viewBounds: bounds,
                    sourceImage: sourceImage,
                    scale: scale,
                    mosaicBounds: selectionRect
                )
                ctx.restoreGState()
            }
        }

        // 4. Selection border, handles, and dimension badge
        if activeRect.width >= 2 && activeRect.height >= 2 {
            drawSelectionChrome(activeRect, showHandles: phase != .idleHover, in: ctx)
            drawDimensionBadge(for: activeRect, in: ctx)
        }

        // 5. Pixel magnifier loupe during idleHover or draggingSelection
        if isMouseInside {
            switch phase {
            case .idleHover, .draggingSelection:
                drawMagnifierLoupe(at: mousePosition, in: ctx, sourceImage: sourceImage)
            case .selected:
                break
            }
        }
    }

    private func drawSelectionChrome(_ rect: CGRect, showHandles: Bool, in ctx: CGContext) {
        let wechatGreen = NSColor(srgbRed: 0.298, green: 0.851, blue: 0.392, alpha: 1.0)
        ctx.saveGState()
        ctx.setStrokeColor(wechatGreen.cgColor)
        ctx.setLineWidth(1.8)
        ctx.stroke(rect)

        if showHandles {
            let handleSize: CGFloat = 6.0
            for center in handleCenters(for: rect) {
                let box = CGRect(
                    x: center.x - handleSize * 0.5,
                    y: center.y - handleSize * 0.5,
                    width: handleSize,
                    height: handleSize
                )
                ctx.setFillColor(wechatGreen.cgColor)
                ctx.fill(box)
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.85).cgColor)
                ctx.setLineWidth(0.7)
                ctx.stroke(box)
            }
        }
        ctx.restoreGState()
    }

    private func drawDimensionBadge(for rect: CGRect, in ctx: CGContext) {
        let pxW = max(1, Int(round(rect.width * scale)))
        let pxH = max(1, Int(round(rect.height * scale)))
        let text = "\(pxW) × \(pxH)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let textSize = str.size()
        let padX: CGFloat = 7
        let padY: CGFloat = 3
        let badgeW = textSize.width + padX * 2
        let badgeH = textSize.height + padY * 2

        var badgeX = rect.minX
        var badgeY = rect.maxY + 6
        if badgeY + badgeH > bounds.height - 4 {
            badgeY = rect.maxY - badgeH - 6
            badgeX = rect.minX + 6
        }
        badgeX = min(max(4, badgeX), bounds.width - badgeW - 4)

        let badgeRect = CGRect(x: badgeX, y: badgeY, width: badgeW, height: badgeH)
        ctx.saveGState()
        let path = CGPath(roundedRect: badgeRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.setFillColor(NSColor(white: 0.08, alpha: 0.78).cgColor)
        ctx.addPath(path)
        ctx.fillPath()

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        str.draw(at: NSPoint(x: badgeRect.minX + padX, y: badgeRect.minY + padY))
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    private func drawMagnifierLoupe(at point: CGPoint, in ctx: CGContext, sourceImage: CGImage) {
        let loupeW: CGFloat = 112
        let loupeH: CGFloat = 136
        let previewH: CGFloat = 96

        var originX = point.x + 18
        var originY = point.y - loupeH - 14
        if originX + loupeW > bounds.width - 8 {
            originX = point.x - loupeW - 18
        }
        if originY < 8 {
            originY = point.y + 18
        }

        let loupeRect = CGRect(x: originX, y: originY, width: loupeW, height: loupeH)
        let previewRect = CGRect(x: originX, y: originY + (loupeH - previewH), width: loupeW, height: previewH)

        // Crop small region around cursor in CGImage pixel space
        let sampleRadiusPx = Int(round(7 * scale))
        let pxX = Int(round(point.x * scale))
        let pxY = Int(round((bounds.height - point.y) * scale))
        let cropX = max(0, min(sourceImage.width - 1, pxX - sampleRadiusPx))
        let cropY = max(0, min(sourceImage.height - 1, pxY - sampleRadiusPx))
        let cropW = max(1, min(sourceImage.width - cropX, sampleRadiusPx * 2 + 1))
        let cropH = max(1, min(sourceImage.height - cropY, sampleRadiusPx * 2 + 1))

        ctx.saveGState()
        let outerPath = CGPath(roundedRect: loupeRect, cornerWidth: 7, cornerHeight: 7, transform: nil)
        ctx.addPath(outerPath)
        ctx.clip()

        if let zoomCrop = sourceImage.cropping(to: CGRect(x: cropX, y: cropY, width: cropW, height: cropH)) {
            ctx.interpolationQuality = .none
            ctx.draw(zoomCrop, in: previewRect)
        }

        // Crosshair inside loupe preview
        ctx.setStrokeColor(NSColor(srgbRed: 0.298, green: 0.851, blue: 0.392, alpha: 0.9).cgColor)
        ctx.setLineWidth(1.0)
        ctx.move(to: CGPoint(x: previewRect.midX, y: previewRect.minY))
        ctx.addLine(to: CGPoint(x: previewRect.midX, y: previewRect.maxY))
        ctx.move(to: CGPoint(x: previewRect.minX, y: previewRect.midY))
        ctx.addLine(to: CGPoint(x: previewRect.maxX, y: previewRect.midY))
        ctx.strokePath()

        // Info footer
        let infoRect = CGRect(x: originX, y: originY, width: loupeW, height: loupeH - previewH)
        ctx.setFillColor(NSColor(white: 0.10, alpha: 0.92).cgColor)
        ctx.fill(infoRect)

        let hex = colorHexUnderCursor() ?? "#------"
        let coordText = "(\(pxX), \(pxY))\n\(hex) · 按 C 复制"
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        pStyle.lineSpacing = 1.5
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: pStyle
        ]
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        (coordText as NSString).draw(in: infoRect.insetBy(dx: 4, dy: 4), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()

        // Loupe border
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1.0)
        ctx.addPath(outerPath)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - Drag Helpers

    private func handleSelectedDrag(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        switch dragOperation {
        case .none:
            break

        case let .moveSelection(offset):
            var newOrigin = CGPoint(x: point.x - offset.x, y: point.y - offset.y)
            newOrigin.x = max(0, min(bounds.width - selectionRect.width, newOrigin.x))
            newOrigin.y = max(0, min(bounds.height - selectionRect.height, newOrigin.y))
            selectionRect.origin = newOrigin
            canvasDelegate?.selectionDidChange(selectionRect, isInteractiveDragging: true)
            needsDisplay = true

        case let .resizeSelection(handle):
            selectionRect = resizedRect(from: selectionRect, handle: handle, to: point)
            canvasDelegate?.selectionDidChange(selectionRect, isInteractiveDragging: true)
            needsDisplay = true

        case let .drawShape(start, _):
            let constrained = constrainShapePoint(start: start, end: point, modifiers: modifiers)
            dragOperation = .drawShape(start: start, current: constrained)
            needsDisplay = true

        case var .drawStroke(points):
            if let last = points.last, hypot(point.x - last.x, point.y - last.y) >= 2.0 {
                points.append(point)
                dragOperation = .drawStroke(points: points)
                needsDisplay = true
            }

        case let .moveAnnotation(index, lastPoint):
            guard annotations.indices.contains(index) else { return }
            let delta = CGSize(width: point.x - lastPoint.x, height: point.y - lastPoint.y)
            annotations[index] = annotations[index].translated(by: delta)
            dragOperation = .moveAnnotation(index: index, lastPoint: point)
            needsDisplay = true
        }
    }

    private func finishSelectedDrag(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        switch dragOperation {
        case .moveSelection, .resizeSelection:
            selectionRect = clampedRect(selectionRect)
            canvasDelegate?.selectionDidChange(selectionRect, isInteractiveDragging: false)

        case let .drawShape(start, _):
            let end = constrainShapePoint(start: start, end: point, modifiers: modifiers)
            if let item = makeShapeItem(start: start, end: end) {
                annotations.append(item)
            }

        case let .drawStroke(points):
            if !points.isEmpty {
                switch toolState.activeTool {
                case .brush:
                    annotations.append(.brush(
                        points: points,
                        color: toolState.selectedColor,
                        lineWidth: toolState.currentStrokeWidth
                    ))
                case .mosaic:
                    annotations.append(.mosaic(
                        points: points,
                        lineWidth: toolState.currentMosaicWidth,
                        style: toolState.mosaicStyle
                    ))
                default:
                    break
                }
            }

        case .moveAnnotation, .none:
            break
        }
        dragOperation = .none
        needsDisplay = true
    }

    private func inProgressAnnotationItem() -> AnnotationItem? {
        switch dragOperation {
        case let .drawShape(start, current):
            return makeShapeItem(start: start, end: current)
        case let .drawStroke(points):
            switch toolState.activeTool {
            case .brush:
                return .brush(points: points, color: toolState.selectedColor, lineWidth: toolState.currentStrokeWidth)
            case .mosaic:
                return .mosaic(points: points, lineWidth: toolState.currentMosaicWidth, style: toolState.mosaicStyle)
            default:
                return nil
            }
        default:
            return nil
        }
    }

    private func makeShapeItem(start: CGPoint, end: CGPoint) -> AnnotationItem? {
        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        switch toolState.activeTool {
        case .rectangle:
            guard rect.width >= 3 || rect.height >= 3 else { return nil }
            return .rectangle(rect: rect, color: toolState.selectedColor, lineWidth: toolState.currentStrokeWidth)
        case .ellipse:
            guard rect.width >= 3 || rect.height >= 3 else { return nil }
            return .ellipse(rect: rect, color: toolState.selectedColor, lineWidth: toolState.currentStrokeWidth)
        case .arrow:
            guard hypot(end.x - start.x, end.y - start.y) >= 6 else { return nil }
            return .arrow(start: start, end: end, color: toolState.selectedColor, lineWidth: toolState.currentStrokeWidth)
        default:
            return nil
        }
    }

    private func constrainShapePoint(start: CGPoint, end: CGPoint, modifiers: NSEvent.ModifierFlags) -> CGPoint {
        guard modifiers.contains(.shift) else { return end }
        let dx = end.x - start.x
        let dy = end.y - start.y
        if toolState.activeTool == .rectangle || toolState.activeTool == .ellipse {
            let side = max(abs(dx), abs(dy))
            return CGPoint(
                x: start.x + (dx >= 0 ? side : -side),
                y: start.y + (dy >= 0 ? side : -side)
            )
        }
        return end
    }

    // MARK: - Inline Text Editor

    private func openTextEditor(at point: CGPoint, initialText: String, color: NSColor, fontSize: CGFloat) {
        removeTextEditor(commit: true)

        let editor = InlineTextEditorView(
            origin: point,
            maxBounds: selectionRect,
            initialText: initialText,
            color: color,
            fontSize: fontSize
        )
        editor.onCommit = { [weak self] text in
            guard let self else { return }
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let textOrigin = CGPoint(x: editor.frame.minX + 4, y: editor.frame.minY + 3)
                self.annotations.append(.text(
                    origin: textOrigin,
                    text: text,
                    color: editor.textColor,
                    fontSize: editor.fontSize
                ))
            }
            editor.removeFromSuperview()
            if self.activeTextEditor === editor {
                self.activeTextEditor = nil
            }
            self.window?.makeFirstResponder(self)
            self.needsDisplay = true
        }
        addSubview(editor)
        activeTextEditor = editor
        window?.makeFirstResponder(editor.textView)
    }

    private func removeTextEditor(commit: Bool) {
        guard let editor = activeTextEditor else { return }
        if commit {
            editor.commitNow()
        } else {
            editor.removeFromSuperview()
            activeTextEditor = nil
        }
    }

    // MARK: - Actions & Output

    private func undoLastAnnotation() {
        removeTextEditor(commit: false)
        guard !annotations.isEmpty else { return }
        annotations.removeLast()
        let hasMosaic = annotations.contains { item in
            if case .mosaic = item { return true }
            return false
        }
        if !hasMosaic {
            renderer.clearCaches()
        }
        needsDisplay = true
    }

    private func renderFinalSelectionImage() -> CGImage? {
        removeTextEditor(commit: true)
        guard let sourceImage,
              selectionRect.width >= 2,
              selectionRect.height >= 2 else {
            return nil
        }
        return renderer.renderCroppedImage(
            selectionRect: selectionRect,
            viewBounds: bounds,
            sourceImage: sourceImage,
            scale: scale,
            annotations: annotations
        )
    }

    private func confirmAndCopy() {
        guard let output = renderFinalSelectionImage() else { return }
        canvasDelegate?.selectionDidConfirm(finalImage: output)
    }

    private func requestSave() {
        guard let output = renderFinalSelectionImage() else { return }
        canvasDelegate?.selectionDidRequestSave(finalImage: output)
    }

    private func requestPin() {
        let rect = selectionRect
        guard let output = renderFinalSelectionImage() else { return }
        canvasDelegate?.selectionDidRequestPin(finalImage: output, selectionRect: rect)
    }

    private func cancelCapture() {
        removeTextEditor(commit: false)
        canvasDelegate?.selectionDidCancel()
    }

    // MARK: - Hit Testing & Geometry

    private func updateHoverState() {
        guard case .idleHover = phase else { return }
        hoveredWindowRect = windowDetector.window(at: mousePosition)?.frameInView
        needsDisplay = true
    }

    private func hitTestMovableAnnotation(at point: CGPoint) -> Int? {
        for idx in annotations.indices.reversed() {
            if let rect = annotations[idx].movableBounds(), rect.contains(point) {
                return idx
            }
        }
        return nil
    }

    private func handleCenters(for rect: CGRect) -> [CGPoint] {
        [
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.midX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.midY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.midX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.midY)
        ]
    }

    private func hitTestHandle(at point: CGPoint) -> Handle? {
        let centers = handleCenters(for: selectionRect)
        let handles = Handle.allCases
        for (handle, center) in zip(handles, centers) {
            let hitBox = CGRect(x: center.x - 7, y: center.y - 7, width: 14, height: 14)
            if hitBox.contains(point) {
                return handle
            }
        }
        return nil
    }

    private func resizedRect(from rect: CGRect, handle: Handle, to point: CGPoint) -> CGRect {
        var minX = rect.minX
        var maxX = rect.maxX
        var minY = rect.minY
        var maxY = rect.maxY
        let minSide: CGFloat = 12

        switch handle {
        case .topLeft:
            minX = min(point.x, maxX - minSide)
            maxY = max(point.y, minY + minSide)
        case .top:
            maxY = max(point.y, minY + minSide)
        case .topRight:
            maxX = max(point.x, minX + minSide)
            maxY = max(point.y, minY + minSide)
        case .right:
            maxX = max(point.x, minX + minSide)
        case .bottomRight:
            maxX = max(point.x, minX + minSide)
            minY = min(point.y, maxY - minSide)
        case .bottom:
            minY = min(point.y, maxY - minSide)
        case .bottomLeft:
            minX = min(point.x, maxX - minSide)
            minY = min(point.y, maxY - minSide)
        case .left:
            minX = min(point.x, maxX - minSide)
        }
        return clampedRect(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
    }

    private func clampToBounds(_ pt: CGPoint) -> CGPoint {
        CGPoint(
            x: max(0, min(bounds.width, pt.x)),
            y: max(0, min(bounds.height, pt.y))
        )
    }

    private func clampedRect(_ rect: CGRect) -> CGRect {
        let r = rect.standardized.intersection(bounds)
        return r.isNull ? .zero : r
    }

    private func updateCursor(at point: CGPoint) {
        switch phase {
        case .idleHover, .draggingSelection:
            NSCursor.crosshair.set()
        case .selected:
            if let handle = hitTestHandle(at: point) {
                switch handle {
                case .left, .right:
                    NSCursor.resizeLeftRight.set()
                case .top, .bottom:
                    NSCursor.resizeUpDown.set()
                default:
                    NSCursor.crosshair.set()
                }
            } else if toolState.activeTool == .text && selectionRect.contains(point) {
                NSCursor.iBeam.set()
            } else if toolState.activeTool != nil && selectionRect.contains(point) {
                NSCursor.crosshair.set()
            } else if selectionRect.contains(point) {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
    }

    private func colorHexUnderCursor() -> String? {
        guard let sourceImage else { return nil }
        let pxX = max(0, min(sourceImage.width - 1, Int(round(mousePosition.x * scale))))
        let pxY = max(0, min(sourceImage.height - 1, Int(round((bounds.height - mousePosition.y) * scale))))
        guard let pixel = sourceImage.cropping(to: CGRect(x: pxX, y: pxY, width: 1, height: 1)) else {
            return nil
        }
        var rgba = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return String(format: "#%02X%02X%02X", rgba[0], rgba[1], rgba[2])
    }
}

// MARK: - Inline Text Editor

private final class InlineTextEditorView: NSView, NSTextViewDelegate {
    let textView = NSTextView()
    private(set) var textColor: NSColor
    private(set) var fontSize: CGFloat
    private let maxBounds: CGRect
    var onCommit: ((String) -> Void)?
    private var hasCommitted = false

    init(origin: CGPoint, maxBounds: CGRect, initialText: String, color: NSColor, fontSize: CGFloat) {
        self.textColor = color
        self.fontSize = fontSize
        self.maxBounds = maxBounds

        let initW: CGFloat = min(220, max(90, maxBounds.maxX - origin.x))
        let initH: CGFloat = max(30, fontSize + 12)
        let clampedX = max(maxBounds.minX, min(maxBounds.maxX - 90, origin.x))
        let clampedY = max(maxBounds.minY, min(maxBounds.maxY - initH, origin.y - initH * 0.5))

        super.init(frame: NSRect(x: clampedX, y: clampedY, width: initW, height: initH))
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0, alpha: 0.16).cgColor
        layer?.cornerRadius = 3

        textView.frame = bounds.insetBy(dx: 4, dy: 3)
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: max(80, maxBounds.maxX - clampedX - 10), height: 2000)
        textView.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        textView.textColor = color
        textView.insertionPointColor = color
        textView.string = initialText
        textView.delegate = self

        addSubview(textView)
        resizeToFit()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateStyle(color: NSColor, fontSize: CGFloat) {
        self.textColor = color
        self.fontSize = fontSize
        textView.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
        textView.textColor = color
        textView.insertionPointColor = color
        resizeToFit()
    }

    func commitNow() {
        guard !hasCommitted else { return }
        hasCommitted = true
        onCommit?(textView.string)
    }

    override func draw(_ dirtyRect: NSRect) {
        let dash = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        let pattern: [CGFloat] = [4, 3]
        dash.setLineDash(pattern, count: 2, phase: 0)
        dash.lineWidth = 1.0
        NSColor.white.withAlphaComponent(0.9).setStroke()
        dash.stroke()
    }

    func textDidChange(_ notification: Notification) {
        resizeToFit()
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if !textView.hasMarkedText() {
                commitNow()
                return true
            }
        }
        return false
    }

    private func resizeToFit() {
        guard let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container)
        let newW = min(max(90, ceil(used.width) + 20), max(90, maxBounds.maxX - frame.minX))
        let newH = max(fontSize + 12, ceil(used.height) + 10)
        frame.size = NSSize(width: newW, height: newH)
        textView.frame = bounds.insetBy(dx: 4, dy: 3)
        needsDisplay = true
    }
}
