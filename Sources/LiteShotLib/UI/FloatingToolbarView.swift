import AppKit

public protocol FloatingToolbarDelegate: AnyObject {
    func toolbarDidSelectTool(_ tool: AnnotationTool?)
    func toolbarDidUpdateToolState()
    func toolbarDidRequestUndo()
    func toolbarDidRequestSave()
    func toolbarDidRequestPin()
    func toolbarDidRequestCancel()
    func toolbarDidRequestConfirm()
}

/// WeChat-style floating toolbar with exact left-to-right tool groups and dynamic parameter sub-bar.
public final class FloatingToolbarView: NSView {
    public weak var delegate: FloatingToolbarDelegate?
    public let toolState: AnnotationToolState

    public static let mainBarHeight: CGFloat = 42
    public static let subBarSpacing: CGFloat = 6

    private let mainBar = NSVisualEffectView()
    private let subBar = NSVisualEffectView()

    private var toolButtons: [(tool: AnnotationTool, button: ToolbarIconButton)] = []
    private var undoButton: ToolbarIconButton!

    private var isSubBarAbove = false

    public init(toolState: AnnotationToolState) {
        self.toolState = toolState
        super.init(frame: .zero)
        wantsLayer = true
        appearance = NSAppearance(named: .aqua)
        setupMainBar()
        setupSubBar()
        layoutContainers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func preferredSize() -> NSSize {
        let mainW = mainBar.frame.width
        let subW = subBar.isHidden ? 0 : subBar.frame.width
        let totalW = max(mainW, subW)
        let totalH = subBar.isHidden
            ? Self.mainBarHeight
            : Self.mainBarHeight + Self.subBarSpacing + subBar.frame.height
        return NSSize(width: totalW, height: totalH)
    }

    public func updateSubBarPlacement(placeAbove: Bool) {
        isSubBarAbove = placeAbove
        layoutContainers()
    }

    public func updateUndoEnabled(_ enabled: Bool) {
        undoButton.isEnabled = enabled
        undoButton.alphaValue = enabled ? 1.0 : 0.35
    }

    public func syncToolSelectionUI() {
        for entry in toolButtons {
            entry.button.isSelectedState = (entry.tool == toolState.activeTool)
        }
        rebuildSubBarIfNeeded()
        layoutContainers()
    }

    // MARK: - Build Main Bar

    private func setupMainBar() {
        mainBar.material = .popover
        mainBar.state = .active
        mainBar.blendingMode = .withinWindow
        mainBar.wantsLayer = true
        mainBar.layer?.cornerRadius = 8
        mainBar.layer?.borderWidth = 0.5
        mainBar.layer?.borderColor = NSColor(white: 0, alpha: 0.14).cgColor
        mainBar.layer?.backgroundColor = NSColor(srgbRed: 0.975, green: 0.975, blue: 0.975, alpha: 0.96).cgColor
        mainBar.shadow = makeDropShadow()
        addSubview(mainBar)

        let btnSize = NSSize(width: 32, height: 32)
        let padX: CGFloat = 8
        let gap: CGFloat = 2
        var x = padX

        func addToolButton(_ tool: AnnotationTool, kind: ToolbarIconKind, tip: String) {
            let btn = ToolbarIconButton(
                frame: NSRect(x: x, y: 5, width: btnSize.width, height: btnSize.height),
                iconKind: kind,
                baseColor: NSColor(white: 0.25, alpha: 1.0),
                selectedColor: NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 1.0)
            )
            btn.toolTip = tip
            btn.onClick = { [weak self] in
                self?.toggleTool(tool)
            }
            mainBar.addSubview(btn)
            toolButtons.append((tool, btn))
            x += btnSize.width + gap
        }

        func addActionButton(kind: ToolbarIconKind, color: NSColor, tip: String, action: @escaping () -> Void) -> ToolbarIconButton {
            let btn = ToolbarIconButton(
                frame: NSRect(x: x, y: 5, width: btnSize.width, height: btnSize.height),
                iconKind: kind,
                baseColor: color,
                selectedColor: color
            )
            btn.toolTip = tip
            btn.onClick = action
            mainBar.addSubview(btn)
            x += btnSize.width + gap
            return btn
        }

        func addDivider() {
            x += 4
            let div = NSView(frame: NSRect(x: x, y: 11, width: 1, height: 20))
            div.wantsLayer = true
            div.layer?.backgroundColor = NSColor(white: 0, alpha: 0.13).cgColor
            mainBar.addSubview(div)
            x += 5
        }

        // Group 1: 矩形方框 / 圆 / 表情符号 / 箭头 / 画笔 / 马赛克 / 文字
        addToolButton(.rectangle, kind: .rectangle, tip: "矩形方框")
        addToolButton(.ellipse, kind: .ellipse, tip: "圆形 / 椭圆")
        addToolButton(.emoji, kind: .emoji, tip: "表情符号")
        addToolButton(.arrow, kind: .arrow, tip: "箭头")
        addToolButton(.brush, kind: .brush, tip: "画笔")
        addToolButton(.mosaic, kind: .mosaic, tip: "马赛克")
        addToolButton(.text, kind: .text, tip: "文字")

        addDivider()

        // Group 2: 撤销 / 保存 / 钉图 / 取消 / 完成
        undoButton = addActionButton(
            kind: .undo,
            color: NSColor(white: 0.25, alpha: 1.0),
            tip: "撤销 (⌘Z)"
        ) { [weak self] in
            self?.delegate?.toolbarDidRequestUndo()
        }
        undoButton.isEnabled = false
        undoButton.alphaValue = 0.35

        _ = addActionButton(
            kind: .save,
            color: NSColor(white: 0.25, alpha: 1.0),
            tip: "保存 PNG (⌘S)"
        ) { [weak self] in
            self?.delegate?.toolbarDidRequestSave()
        }

        _ = addActionButton(
            kind: .pin,
            color: NSColor(white: 0.25, alpha: 1.0),
            tip: "钉图到屏幕"
        ) { [weak self] in
            self?.delegate?.toolbarDidRequestPin()
        }

        _ = addActionButton(
            kind: .cancel,
            color: NSColor(srgbRed: 0.980, green: 0.318, blue: 0.318, alpha: 1.0),
            tip: "取消截图 (Esc / 右键)"
        ) { [weak self] in
            self?.delegate?.toolbarDidRequestCancel()
        }

        _ = addActionButton(
            kind: .confirm,
            color: NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 1.0),
            tip: "完成并复制到剪贴板 (Enter)"
        ) { [weak self] in
            self?.delegate?.toolbarDidRequestConfirm()
        }

        let totalW = x - gap + padX
        mainBar.frame = NSRect(x: 0, y: 0, width: totalW, height: Self.mainBarHeight)
    }

    private func toggleTool(_ tool: AnnotationTool) {
        if toolState.activeTool == tool {
            toolState.activeTool = nil
        } else {
            toolState.activeTool = tool
        }
        syncToolSelectionUI()
        delegate?.toolbarDidSelectTool(toolState.activeTool)
    }

    // MARK: - Dynamic Parameter Sub-bar

    private func setupSubBar() {
        subBar.material = .popover
        subBar.state = .active
        subBar.blendingMode = .withinWindow
        subBar.wantsLayer = true
        subBar.layer?.cornerRadius = 7
        subBar.layer?.borderWidth = 0.5
        subBar.layer?.borderColor = NSColor(white: 0, alpha: 0.14).cgColor
        subBar.layer?.backgroundColor = NSColor(srgbRed: 0.975, green: 0.975, blue: 0.975, alpha: 0.96).cgColor
        subBar.shadow = makeDropShadow()
        subBar.isHidden = true
        addSubview(subBar)
    }

    private func rebuildSubBarIfNeeded() {
        subBar.subviews.forEach { $0.removeFromSuperview() }
        guard let tool = toolState.activeTool else {
            subBar.isHidden = true
            return
        }
        subBar.isHidden = false

        switch tool {
        case .rectangle, .ellipse, .arrow, .brush:
            buildStrokeAndColorSubBar()
        case .mosaic:
            buildMosaicSubBar()
        case .text:
            buildTextSubBar()
        case .emoji:
            buildEmojiSubBar()
        }
    }

    private func buildStrokeAndColorSubBar() {
        let h: CGFloat = 36
        var x: CGFloat = 10
        let radii: [CGFloat] = [3.0, 5.0, 7.5]

        for (idx, r) in radii.enumerated() {
            let btn = SizeDotButton(
                frame: NSRect(x: x, y: 5, width: 26, height: 26),
                dotRadius: r,
                isSelected: toolState.strokeWidthIndex == idx
            )
            btn.onClick = { [weak self] in
                self?.toolState.strokeWidthIndex = idx
                self?.rebuildSubBarIfNeeded()
                self?.delegate?.toolbarDidUpdateToolState()
            }
            subBar.addSubview(btn)
            x += 28
        }

        x = addSubBarDivider(at: x + 2, barHeight: h)
        x = addColorSwatches(at: x + 2, barHeight: h)
        subBar.frame = NSRect(x: 0, y: 0, width: x + 8, height: h)
    }

    private func buildMosaicSubBar() {
        let h: CGFloat = 36
        var x: CGFloat = 10
        let radii: [CGFloat] = [4.0, 6.5, 9.0]

        for (idx, r) in radii.enumerated() {
            let btn = SizeDotButton(
                frame: NSRect(x: x, y: 5, width: 26, height: 26),
                dotRadius: r,
                isSelected: toolState.mosaicWidthIndex == idx
            )
            btn.onClick = { [weak self] in
                self?.toolState.mosaicWidthIndex = idx
                self?.rebuildSubBarIfNeeded()
                self?.delegate?.toolbarDidUpdateToolState()
            }
            subBar.addSubview(btn)
            x += 28
        }

        x = addSubBarDivider(at: x + 2, barHeight: h)

        let styles: [(MosaicStyle, String)] = [(.pixelate, "像素"), (.blur, "模糊")]
        for (style, title) in styles {
            let pill = PillChoiceButton(
                frame: NSRect(x: x + 2, y: 6, width: 46, height: 24),
                title: title,
                isSelected: toolState.mosaicStyle == style
            )
            pill.onClick = { [weak self] in
                self?.toolState.mosaicStyle = style
                self?.rebuildSubBarIfNeeded()
                self?.delegate?.toolbarDidUpdateToolState()
            }
            subBar.addSubview(pill)
            x += 50
        }

        subBar.frame = NSRect(x: 0, y: 0, width: x + 8, height: h)
    }

    private func buildTextSubBar() {
        let h: CGFloat = 36
        var x: CGFloat = 10
        let labels = ["小", "中", "大"]

        for (idx, label) in labels.enumerated() {
            let pill = PillChoiceButton(
                frame: NSRect(x: x, y: 6, width: 28, height: 24),
                title: label,
                isSelected: toolState.textSizeIndex == idx
            )
            pill.onClick = { [weak self] in
                self?.toolState.textSizeIndex = idx
                self?.rebuildSubBarIfNeeded()
                self?.delegate?.toolbarDidUpdateToolState()
            }
            subBar.addSubview(pill)
            x += 31
        }

        x = addSubBarDivider(at: x + 2, barHeight: h)
        x = addColorSwatches(at: x + 2, barHeight: h)
        subBar.frame = NSRect(x: 0, y: 0, width: x + 8, height: h)
    }

    private func buildEmojiSubBar() {
        let cols = 8
        let rows = (AnnotationPresets.emojis.count + cols - 1) / cols
        let cellSize: CGFloat = 30
        let gridW = CGFloat(cols) * cellSize
        let padX: CGFloat = 10
        let headerH: CGFloat = 32
        let totalH = headerH + CGFloat(rows) * cellSize + 8
        let totalW = max(260, gridW + padX * 2)

        // Size selector header row
        var hx: CGFloat = padX
        let labels = ["小", "中", "大"]
        for (idx, label) in labels.enumerated() {
            let pill = PillChoiceButton(
                frame: NSRect(x: hx, y: totalH - 28, width: 32, height: 22),
                title: label,
                isSelected: toolState.emojiSizeIndex == idx
            )
            pill.onClick = { [weak self] in
                self?.toolState.emojiSizeIndex = idx
                self?.rebuildSubBarIfNeeded()
                self?.delegate?.toolbarDidUpdateToolState()
            }
            subBar.addSubview(pill)
            hx += 36
        }

        let hint = NSTextField(labelWithString: "点击表情并在框内放置")
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = NSColor(white: 0.45, alpha: 1)
        hint.frame = NSRect(x: hx + 6, y: totalH - 25, width: totalW - hx - 14, height: 16)
        subBar.addSubview(hint)

        for (index, emoji) in AnnotationPresets.emojis.enumerated() {
            let r = index / cols
            let c = index % cols
            let x = padX + CGFloat(c) * cellSize
            let y = totalH - headerH - CGFloat(r + 1) * cellSize - 2

            let btn = EmojiCellButton(
                frame: NSRect(x: x, y: y, width: cellSize, height: cellSize),
                emoji: emoji,
                isSelected: toolState.selectedEmoji == emoji
            )
            btn.onClick = { [weak self] in
                self?.toolState.selectedEmoji = emoji
                self?.rebuildSubBarIfNeeded()
                self?.delegate?.toolbarDidUpdateToolState()
            }
            subBar.addSubview(btn)
        }

        subBar.frame = NSRect(x: 0, y: 0, width: totalW, height: totalH)
    }

    private func addSubBarDivider(at x: CGFloat, barHeight: CGFloat) -> CGFloat {
        let div = NSView(frame: NSRect(x: x, y: 8, width: 1, height: barHeight - 16))
        div.wantsLayer = true
        div.layer?.backgroundColor = NSColor(white: 0, alpha: 0.13).cgColor
        subBar.addSubview(div)
        return x + 5
    }

    private func addColorSwatches(at startX: CGFloat, barHeight: CGFloat) -> CGFloat {
        var x = startX
        for swatch in PaletteColor.wechatPalette {
            let isSelected = colorsEqual(toolState.selectedColor, swatch.color)
            let btn = ColorSwatchButton(
                frame: NSRect(x: x, y: (barHeight - 22) * 0.5, width: 22, height: 22),
                swatchColor: swatch.color,
                isSelected: isSelected
            )
            btn.toolTip = swatch.name
            btn.onClick = { [weak self] in
                self?.toolState.selectedColor = swatch.color
                self?.rebuildSubBarIfNeeded()
                self?.delegate?.toolbarDidUpdateToolState()
            }
            subBar.addSubview(btn)
            x += 25
        }
        return x
    }

    private func colorsEqual(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let ca = a.usingColorSpace(.sRGB),
              let cb = b.usingColorSpace(.sRGB) else { return false }
        return abs(ca.redComponent - cb.redComponent) < 0.02
            && abs(ca.greenComponent - cb.greenComponent) < 0.02
            && abs(ca.blueComponent - cb.blueComponent) < 0.02
    }

    private func layoutContainers() {
        let size = preferredSize()
        frame.size = size

        if subBar.isHidden {
            mainBar.frame.origin = CGPoint(x: max(0, (size.width - mainBar.frame.width) * 0.5), y: 0)
        } else if isSubBarAbove {
            mainBar.frame.origin = CGPoint(x: 0, y: 0)
            subBar.frame.origin = CGPoint(x: 0, y: Self.mainBarHeight + Self.subBarSpacing)
        } else {
            subBar.frame.origin = CGPoint(x: 0, y: 0)
            mainBar.frame.origin = CGPoint(x: 0, y: subBar.frame.height + Self.subBarSpacing)
        }
    }

    private func makeDropShadow() -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.22)
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        return shadow
    }
}

// MARK: - Lightweight Custom Controls

private final class HoverHighlightButton: NSView {
    var onClick: (() -> Void)?
    var isHovered = false { didSet { needsDisplay = true } }
    var isEnabled = true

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
        if isEnabled { isHovered = true }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        onClick?()
    }
}

private final class ToolbarIconButton: NSView {
    var onClick: (() -> Void)?
    var isEnabled = true { didSet { needsDisplay = true } }
    var isSelectedState = false { didSet { needsDisplay = true } }
    private var isHovered = false { didSet { needsDisplay = true } }

    private let iconKind: ToolbarIconKind
    private let baseColor: NSColor
    private let selectedColor: NSColor
    private lazy var normalImage = ToolbarIcons.icon(for: iconKind, color: baseColor)
    private lazy var selectedImage = ToolbarIcons.icon(for: iconKind, color: selectedColor)

    init(frame: NSRect, iconKind: ToolbarIconKind, baseColor: NSColor, selectedColor: NSColor) {
        self.iconKind = iconKind
        self.baseColor = baseColor
        self.selectedColor = selectedColor
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        if isEnabled { isHovered = true }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        if isSelectedState {
            NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 0.14).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5).fill()
        } else if isHovered && isEnabled {
            NSColor(white: 0, alpha: 0.06).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5).fill()
        }

        let img = isSelectedState ? selectedImage : normalImage
        let drawRect = NSRect(
            x: (bounds.width - img.size.width) * 0.5,
            y: (bounds.height - img.size.height) * 0.5,
            width: img.size.width,
            height: img.size.height
        )
        img.draw(in: drawRect)
    }
}

private final class SizeDotButton: NSView {
    var onClick: (() -> Void)?
    private let dotRadius: CGFloat
    private let isSelected: Bool
    private var isHovered = false { didSet { needsDisplay = true } }

    init(frame: NSRect, dotRadius: CGFloat, isSelected: Bool) {
        self.dotRadius = dotRadius
        self.isSelected = isSelected
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected {
            NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 0.15).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5).fill()
        } else if isHovered {
            NSColor(white: 0, alpha: 0.06).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5).fill()
        }

        let color: NSColor = isSelected
            ? NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 1)
            : NSColor(white: 0.35, alpha: 1)
        color.setFill()
        let rect = NSRect(
            x: bounds.midX - dotRadius,
            y: bounds.midY - dotRadius,
            width: dotRadius * 2,
            height: dotRadius * 2
        )
        NSBezierPath(ovalIn: rect).fill()
    }
}

private final class ColorSwatchButton: NSView {
    var onClick: (() -> Void)?
    private let swatchColor: NSColor
    private let isSelected: Bool

    init(frame: NSRect, swatchColor: NSColor, isSelected: Bool) {
        self.swatchColor = swatchColor
        self.isSelected = isSelected
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected {
            NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 1).setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 4, yRadius: 4)
            ring.lineWidth = 1.6
            ring.stroke()
        }

        let box = bounds.insetBy(dx: 4, dy: 4)
        swatchColor.setFill()
        let fillPath = NSBezierPath(roundedRect: box, xRadius: 2.5, yRadius: 2.5)
        fillPath.fill()

        NSColor(white: 0, alpha: 0.18).setStroke()
        fillPath.lineWidth = 0.8
        fillPath.stroke()
    }
}

private final class PillChoiceButton: NSView {
    var onClick: (() -> Void)?
    private let title: String
    private let isSelected: Bool
    private var isHovered = false { didSet { needsDisplay = true } }

    init(frame: NSRect, title: String, isSelected: Bool) {
        self.title = title
        self.isSelected = isSelected
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected {
            NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 0.16).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5).fill()
        } else if isHovered {
            NSColor(white: 0, alpha: 0.06).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5).fill()
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: isSelected ? .semibold : .regular),
            .foregroundColor: isSelected
                ? NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 1)
                : NSColor(white: 0.25, alpha: 1)
        ]
        let str = NSAttributedString(string: title, attributes: attrs)
        let sz = str.size()
        str.draw(at: NSPoint(x: (bounds.width - sz.width) * 0.5, y: (bounds.height - sz.height) * 0.5))
    }
}

private final class EmojiCellButton: NSView {
    var onClick: (() -> Void)?
    private let emoji: String
    private let isSelected: Bool
    private var isHovered = false { didSet { needsDisplay = true } }

    init(frame: NSRect, emoji: String, isSelected: Bool) {
        self.emoji = emoji
        self.isSelected = isSelected
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected {
            NSColor(srgbRed: 0.027, green: 0.757, blue: 0.376, alpha: 0.18).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5).fill()
        } else if isHovered {
            NSColor(white: 0, alpha: 0.07).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5).fill()
        }

        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18)]
        let str = NSAttributedString(string: emoji, attributes: attrs)
        let sz = str.size()
        str.draw(at: NSPoint(x: (bounds.width - sz.width) * 0.5, y: (bounds.height - sz.height) * 0.5))
    }
}
