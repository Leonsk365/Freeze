import AppKit

/// Borderless full-screen frozen overlay hosting SelectionCanvasView and FloatingToolbarView.
public final class CaptureOverlayWindow: NSWindow, SelectionCanvasDelegate {
    public var onConfirm: ((CGImage, CGFloat) -> Void)?
    public var onSave: ((CGImage) -> Void)?
    public var onPin: ((CGImage, CGRect, CGFloat) -> Void)?
    public var onCancel: (() -> Void)?
    public var onCopyColorHex: ((String) -> Void)?

    private let captureFrame: CGRect
    private let captureScale: CGFloat
    private let backdropView: BackdropLayerView
    private let canvasView: SelectionCanvasView
    private let toolbarView: FloatingToolbarView

    public init(capturedScreen: CapturedScreen, windows: [DetectedWindow]) {
        self.captureFrame = capturedScreen.frame
        self.captureScale = capturedScreen.scaleFactor

        let localBounds = NSRect(origin: .zero, size: captureFrame.size)
        let globalMouse = NSEvent.mouseLocation
        let initialMouse = CGPoint(
            x: globalMouse.x - captureFrame.minX,
            y: globalMouse.y - captureFrame.minY
        )

        let backdrop = BackdropLayerView(frame: localBounds)
        backdrop.imageScale = captureScale
        backdrop.cgImage = capturedScreen.image
        self.backdropView = backdrop

        self.canvasView = SelectionCanvasView(
            frame: localBounds,
            sourceImage: capturedScreen.image,
            scale: captureScale,
            windows: windows,
            initialMouseLocation: initialMouse
        )
        self.toolbarView = FloatingToolbarView(toolState: canvasView.toolState)

        super.init(
            contentRect: captureFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )

        isReleasedWhenClosed = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        if let screenColorSpace = capturedScreen.screen.colorSpace {
            colorSpace = screenColorSpace
        }
        backgroundColor = .black
        isOpaque = true
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true

        canvasView.canvasDelegate = self
        toolbarView.delegate = canvasView
        toolbarView.isHidden = true

        let rootView = NSView(frame: localBounds)
        rootView.wantsLayer = true
        rootView.addSubview(backdropView)
        rootView.addSubview(canvasView)
        rootView.addSubview(toolbarView)
        contentView = rootView

        makeFirstResponder(canvasView)
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }

    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    public func present() {
        setFrame(captureFrame, display: false)
        contentView?.displayIfNeeded()
        orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        makeKey()
        makeFirstResponder(canvasView)
        NSCursor.crosshair.set()
    }

    public func dismissAndCleanup() {
        toolbarView.isHidden = true
        toolbarView.delegate = nil
        canvasView.canvasDelegate = nil
        backdropView.cgImage = nil
        backdropView.layer?.contents = nil
        canvasView.cleanupResources()
        onConfirm = nil
        onSave = nil
        onPin = nil
        onCancel = nil
        onCopyColorHex = nil
        orderOut(nil)
        close()
    }

    public override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    // MARK: - SelectionCanvasDelegate

    public func selectionDidChange(_ selectionRect: CGRect, isInteractiveDragging: Bool) {
        if isInteractiveDragging || selectionRect.width < 10 || selectionRect.height < 10 {
            toolbarView.isHidden = true
            return
        }

        toolbarView.isHidden = false
        repositionToolbar(around: selectionRect)
    }

    public func selectionDidConfirm(finalImage: CGImage) {
        onConfirm?(finalImage, captureScale)
    }

    public func selectionDidRequestSave(finalImage: CGImage) {
        onSave?(finalImage)
    }

    public func selectionDidRequestPin(finalImage: CGImage, selectionRect: CGRect) {
        let screenRect = CGRect(
            x: captureFrame.minX + selectionRect.minX,
            y: captureFrame.minY + selectionRect.minY,
            width: selectionRect.width,
            height: selectionRect.height
        )
        onPin?(finalImage, screenRect, captureScale)
    }

    public func selectionDidCancel() {
        onCancel?()
    }

    public func selectionDidChangeAnnotationCount(_ count: Int) {
        toolbarView.updateUndoEnabled(count > 0)
    }

    public func selectionDidCopyColorHex(_ hex: String) {
        onCopyColorHex?(hex)
    }

    // MARK: - Smart Toolbar Placement

    private func repositionToolbar(around selectionRect: CGRect) {
        toolbarView.syncToolSelectionUI()
        let barSize = toolbarView.preferredSize()
        let margin: CGFloat = 8
        let boundsW = captureFrame.width
        let boundsH = captureFrame.height

        // Prefer placing toolbar below selection, right-aligned with selection right edge.
        var x = selectionRect.maxX - barSize.width
        x = max(margin, min(boundsW - barSize.width - margin, x))

        let spaceBelow = selectionRect.minY - margin
        let spaceAbove = boundsH - selectionRect.maxY - margin

        let y: CGFloat
        if spaceBelow >= barSize.height + 6 {
            toolbarView.updateSubBarPlacement(placeAbove: false)
            let updatedSize = toolbarView.preferredSize()
            x = max(margin, min(boundsW - updatedSize.width - margin, selectionRect.maxX - updatedSize.width))
            y = selectionRect.minY - updatedSize.height - 6
            toolbarView.frame = NSRect(origin: CGPoint(x: x, y: y), size: updatedSize)
        } else if spaceAbove >= barSize.height + 6 {
            toolbarView.updateSubBarPlacement(placeAbove: true)
            let updatedSize = toolbarView.preferredSize()
            x = max(margin, min(boundsW - updatedSize.width - margin, selectionRect.maxX - updatedSize.width))
            y = selectionRect.maxY + 6
            toolbarView.frame = NSRect(origin: CGPoint(x: x, y: y), size: updatedSize)
        } else {
            // Full-screen or tall selection: place inside bottom-right of selection
            toolbarView.updateSubBarPlacement(placeAbove: true)
            let updatedSize = toolbarView.preferredSize()
            x = max(margin, min(boundsW - updatedSize.width - margin, selectionRect.maxX - updatedSize.width - 10))
            y = max(margin, selectionRect.minY + 12)
            toolbarView.frame = NSRect(origin: CGPoint(x: x, y: y), size: updatedSize)
        }
    }
}

private final class BackdropLayerView: NSView {
    var cgImage: CGImage? {
        didSet { needsDisplay = true }
    }
    var imageScale: CGFloat = 1.0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = cgImage
        layer.contentsScale = imageScale
        layer.contentsGravity = .resize
        layer.isOpaque = true
        CATransaction.commit()
    }
}
