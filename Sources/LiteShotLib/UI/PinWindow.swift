import AppKit

/// Manages all floating pinned screenshot windows and ensures prompt memory release on close.
@MainActor
public final class PinWindowManager {
    private var windows: [PinWindow] = []
    public var onWindowCountChanged: ((Int) -> Void)?

    public var count: Int { windows.count }

    public init() {}

    public func pin(
        image: CGImage,
        screenRect: CGRect,
        scale: CGFloat,
        onSaveRequest: @escaping (CGImage) -> Void,
        onCopyRequest: @escaping (CGImage, CGFloat) -> Void
    ) {
        let win = PinWindow(
            image: image,
            screenRect: screenRect,
            scale: scale,
            onSaveRequest: onSaveRequest,
            onCopyRequest: onCopyRequest
        )
        win.onClose = { [weak self, weak win] in
            guard let self, let win else { return }
            self.windows.removeAll(where: { $0 === win })
            self.onWindowCountChanged?(self.windows.count)
        }
        win.onCloseAll = { [weak self] in
            self?.closeAll()
        }
        windows.append(win)
        win.makeKeyAndOrderFront(nil)
        onWindowCountChanged?(windows.count)
    }

    public func closeAll() {
        let current = windows
        windows.removeAll()
        for win in current {
            win.performCloseCleanup()
        }
        onWindowCountChanged?(0)
    }
}

/// Native resizable macOS window holding a pinned Retina screenshot (WeChat-style).
/// Uses macOS native corner/edge resizing with aspect-ratio lock and a hover-revealed titlebar.
public final class PinWindow: NSWindow, NSWindowDelegate {
    public var onClose: (() -> Void)?
    public var onCloseAll: (() -> Void)?

    public private(set) var isPinnedOnTop: Bool = true

    private var image: CGImage?
    private let scale: CGFloat
    private let baseLogicalSize: NSSize
    private var zoomScale: CGFloat = 1.0
    private let contentImageView: PinImageView
    private var isSuppressingResizeBadge = false
    private var hasNotifiedClose = false

    private let onSaveRequest: (CGImage) -> Void
    private let onCopyRequest: (CGImage, CGFloat) -> Void

    public init(
        image: CGImage,
        screenRect: CGRect,
        scale: CGFloat,
        onSaveRequest: @escaping (CGImage) -> Void,
        onCopyRequest: @escaping (CGImage, CGFloat) -> Void
    ) {
        self.image = image
        self.scale = max(1.0, scale)
        self.baseLogicalSize = NSSize(
            width: max(20, CGFloat(image.width) / self.scale),
            height: max(20, CGFloat(image.height) / self.scale)
        )
        self.onSaveRequest = onSaveRequest
        self.onCopyRequest = onCopyRequest
        self.contentImageView = PinImageView(image: image, logicalSize: baseLogicalSize)

        let initialFrame = NSRect(origin: screenRect.origin, size: baseLogicalSize)
        super.init(
            contentRect: initialFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        delegate = self
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .fullScreenNone]

        // Native aspect-ratio locked window resizing
        contentAspectRatio = baseLogicalSize
        let aspect = baseLogicalSize.width / baseLogicalSize.height
        let minW = max(96.0, round(60.0 * aspect))
        let minH = max(60.0, round(minW / aspect))
        contentMinSize = NSSize(width: minW, height: minH)
        contentMaxSize = NSSize(
            width: baseLogicalSize.width * 5.0,
            height: baseLogicalSize.height * 5.0
        )

        contentImageView.frame = NSRect(origin: .zero, size: baseLogicalSize)
        contentImageView.onScrollZoom = { [weak self] deltaY in
            self?.adjustZoom(deltaY: deltaY)
        }
        contentImageView.onDoubleClick = { [weak self] in
            self?.close()
        }
        contentImageView.onTogglePin = { [weak self] in
            self?.togglePinnedOnTop()
        }
        contentImageView.onHoverChanged = { [weak self] hovered in
            self?.setTrafficLightsVisible(hovered, animated: true)
        }
        contentImageView.onContextMenuAction = { [weak self] action in
            self?.handleContextAction(action)
        }
        contentImageView.isPinnedProvider = { [weak self] in
            self?.isPinnedOnTop ?? true
        }
        contentView = contentImageView

        setTrafficLightsVisible(false, animated: false)
        contentImageView.updatePinAppearance(isPinned: true)
        makeFirstResponder(contentImageView)
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }

    public func togglePinnedOnTop() {
        isPinnedOnTop.toggle()
        level = isPinnedOnTop ? .floating : .normal
        contentImageView.updatePinAppearance(isPinned: isPinnedOnTop)
        contentImageView.showBadge(isPinnedOnTop ? "已置顶" : "已取消置顶")
    }

    public override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { // Esc
            close()
            return
        }
        if flags == .command, let ch = event.charactersIgnoringModifiers?.lowercased() {
            if ch == "c", let image {
                onCopyRequest(image, scale)
                contentImageView.showBadge("已复制")
                return
            }
            if ch == "s", let image {
                onSaveRequest(image)
                return
            }
            if ch == "w" {
                close()
                return
            }
        }
        super.keyDown(with: event)
    }

    public func performCloseCleanup() {
        hasNotifiedClose = true
        releaseImageResources()
        orderOut(nil)
        super.close()
    }

    // MARK: - NSWindowDelegate

    public func windowDidResize(_ notification: Notification) {
        guard !isSuppressingResizeBadge else { return }
        let currentW = contentView?.bounds.width ?? frame.width
        zoomScale = max(0.15, min(5.0, currentW / baseLogicalSize.width))
        contentImageView.showBadge("\(Int(round(zoomScale * 100)))%")
    }

    public func windowWillClose(_ notification: Notification) {
        releaseImageResources()
        guard !hasNotifiedClose else { return }
        hasNotifiedClose = true
        onClose?()
    }

    // MARK: - Helpers

    private func releaseImageResources() {
        image = nil
        contentImageView.cleanupResources()
    }

    private func setTrafficLightsVisible(_ visible: Bool, animated: Bool) {
        let target: CGFloat = visible ? 1.0 : 0.0
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = visible ? 0.14 : 0.18
                for type in buttons {
                    standardWindowButton(type)?.animator().alphaValue = target
                }
            }
        } else {
            for type in buttons {
                standardWindowButton(type)?.alphaValue = target
            }
        }
    }

    private func adjustZoom(deltaY: CGFloat) {
        let factor: CGFloat = deltaY > 0 ? 1.08 : 0.92
        let minZoom = max(0.15, contentMinSize.width / baseLogicalSize.width)
        let nextZoom = max(minZoom, min(5.0, zoomScale * factor))
        applyZoom(nextZoom)
    }

    private func applyZoom(_ newZoom: CGFloat) {
        let oldCenter = CGPoint(x: frame.midX, y: frame.midY)
        zoomScale = newZoom
        let targetContentSize = NSSize(
            width: max(contentMinSize.width, round(baseLogicalSize.width * zoomScale)),
            height: max(contentMinSize.height, round(baseLogicalSize.height * zoomScale))
        )
        let targetFrameSize = frameRect(forContentRect: NSRect(origin: .zero, size: targetContentSize)).size
        let newOrigin = CGPoint(
            x: oldCenter.x - targetFrameSize.width * 0.5,
            y: oldCenter.y - targetFrameSize.height * 0.5
        )
        isSuppressingResizeBadge = true
        setFrame(NSRect(origin: newOrigin, size: targetFrameSize), display: true)
        isSuppressingResizeBadge = false
        contentImageView.showBadge("\(Int(round(zoomScale * 100)))%")
    }

    private func handleContextAction(_ action: PinImageView.ContextAction) {
        switch action {
        case .copy:
            if let image {
                onCopyRequest(image, scale)
                contentImageView.showBadge("已复制")
            }
        case .save:
            if let image {
                onSaveRequest(image)
            }
        case .resetZoom:
            applyZoom(1.0)
        case .togglePin:
            togglePinnedOnTop()
        case let .opacity(value):
            alphaValue = value
        case .close:
            close()
        case .closeAll:
            onCloseAll?()
        }
    }
}

private final class PinImageView: NSView {
    enum ContextAction {
        case copy
        case save
        case resetZoom
        case togglePin
        case opacity(CGFloat)
        case close
        case closeAll
    }

    var onScrollZoom: ((CGFloat) -> Void)?
    var onDoubleClick: (() -> Void)?
    var onTogglePin: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onContextMenuAction: ((ContextAction) -> Void)?
    var isPinnedProvider: (() -> Bool)?

    private var cgImage: CGImage?
    private let headerBar = PinHeaderBarView()
    private let pinButton = NSButton()
    private var badgeText: String?
    private var badgeWorkItem: DispatchWorkItem?
    private var isHovered = false

    init(image: CGImage, logicalSize: NSSize) {
        self.cgImage = image
        super.init(frame: NSRect(origin: .zero, size: logicalSize))
        wantsLayer = true
        setupHeaderBar()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    private func setupHeaderBar() {
        let barH: CGFloat = 30
        headerBar.frame = NSRect(x: 0, y: bounds.height - barH, width: bounds.width, height: barH)
        headerBar.autoresizingMask = [.width, .minYMargin]
        headerBar.alphaValue = 0

        pinButton.frame = NSRect(x: bounds.width - 30, y: 3, width: 24, height: 24)
        pinButton.autoresizingMask = [.minXMargin]
        pinButton.isBordered = false
        pinButton.imagePosition = .imageOnly
        pinButton.target = self
        pinButton.action = #selector(handlePinButton)
        headerBar.addSubview(pinButton)

        addSubview(headerBar)
    }

    func updatePinAppearance(isPinned: Bool) {
        let color: NSColor = isPinned
            ? NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 1.0)
            : NSColor(white: 0.42, alpha: 1.0)
        pinButton.image = ToolbarIcons.icon(for: .pin, color: color)
        pinButton.toolTip = isPinned ? "取消置顶" : "置顶显示"
    }

    func cleanupResources() {
        badgeWorkItem?.cancel()
        badgeWorkItem = nil
        badgeText = nil
        cgImage = nil
        layer?.contents = nil
        onScrollZoom = nil
        onDoubleClick = nil
        onTogglePin = nil
        onHoverChanged = nil
        onContextMenuAction = nil
        isPinnedProvider = nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        setHovered(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(false)
    }

    private func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        onHoverChanged?(hovered)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = hovered ? 0.14 : 0.18
            headerBar.animator().alphaValue = hovered ? 1.0 : 0.0
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        super.mouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > 0.1 else { return }
        onScrollZoom?(event.scrollingDeltaY)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(makeItem("复制图片 (⌘C)", action: #selector(menuCopy)))
        menu.addItem(makeItem("保存 PNG (⌘S)", action: #selector(menuSave)))
        menu.addItem(makeItem("恢复 100% 大小", action: #selector(menuResetZoom)))

        let pinItem = makeItem("置顶显示", action: #selector(menuTogglePin))
        pinItem.state = (isPinnedProvider?() ?? true) ? .on : .off
        menu.addItem(pinItem)

        let opacityItem = NSMenuItem(title: "透明度", action: nil, keyEquivalent: "")
        let opacityMenu = NSMenu()
        for pct in [100, 80, 60, 40] {
            let sub = NSMenuItem(title: "\(pct)%", action: #selector(menuOpacity(_:)), keyEquivalent: "")
            sub.target = self
            sub.tag = pct
            opacityMenu.addItem(sub)
        }
        opacityItem.submenu = opacityMenu
        menu.addItem(opacityItem)

        menu.addItem(.separator())
        menu.addItem(makeItem("关闭钉图 (Esc / 双击)", action: #selector(menuClose)))
        menu.addItem(makeItem("关闭全部钉图", action: #selector(menuCloseAll)))
        return menu
    }

    func showBadge(_ text: String) {
        badgeText = text
        needsDisplay = true
        badgeWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.badgeText = nil
            self?.needsDisplay = true
        }
        badgeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .high
        if let cgImage {
            ctx.draw(cgImage, in: bounds)
        }

        if let badgeText {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let str = NSAttributedString(string: badgeText, attributes: attrs)
            let sz = str.size()
            let pill = CGRect(
                x: (bounds.width - sz.width - 16) * 0.5,
                y: 10,
                width: sz.width + 16,
                height: sz.height + 8
            )
            let path = CGPath(roundedRect: pill, cornerWidth: 6, cornerHeight: 6, transform: nil)
            ctx.setFillColor(NSColor(white: 0.1, alpha: 0.78).cgColor)
            ctx.addPath(path)
            ctx.fillPath()

            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            str.draw(at: NSPoint(x: pill.minX + 8, y: pill.minY + 4))
            NSGraphicsContext.restoreGraphicsState()
        }
        ctx.restoreGState()
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func handlePinButton() { onTogglePin?() }
    @objc private func menuCopy() { onContextMenuAction?(.copy) }
    @objc private func menuSave() { onContextMenuAction?(.save) }
    @objc private func menuResetZoom() { onContextMenuAction?(.resetZoom) }
    @objc private func menuTogglePin() { onContextMenuAction?(.togglePin) }
    @objc private func menuOpacity(_ sender: NSMenuItem) {
        onContextMenuAction?(.opacity(CGFloat(sender.tag) / 100.0))
    }
    @objc private func menuClose() { onContextMenuAction?(.close) }
    @objc private func menuCloseAll() { onContextMenuAction?(.closeAll) }
}

private final class PinHeaderBarView: NSVisualEffectView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .titlebar
        state = .active
        blendingMode = .withinWindow
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.94, green: 0.94, blue: 0.94, alpha: 0.88).cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var mouseDownCanMoveWindow: Bool { true }
}
