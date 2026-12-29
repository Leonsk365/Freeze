import AppKit
import Carbon
import ServiceManagement

/// Preferences window for shortcut recording, launch-at-login, default save directory, and permission status.
@MainActor
public final class PreferencesWindowController: NSWindowController {
    public static let saveDirectoryDefaultsKey = "LiteShot.DefaultSaveDirectory"

    private let hotKeyManager: HotKeyManager
    private let onHotKeyChanged: (HotKeyConfig) -> Void

    private let shortcutButton = ShortcutRecorderButton()
    private let resetButton = NSButton(title: "恢复默认", target: nil, action: nil)
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "登录时自动启动 Freeze", target: nil, action: nil)
    private let savePathLabel = NSTextField(labelWithString: "")
    private let screenPermLabel = NSTextField(labelWithString: "")
    private let axPermLabel = NSTextField(labelWithString: "")

    public init(hotKeyManager: HotKeyManager, onHotKeyChanged: @escaping (HotKeyConfig) -> Void) {
        self.hotKeyManager = hotKeyManager
        self.onHotKeyChanged = onHotKeyChanged

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 330),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Freeze 偏好设置"
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        setupUI()
        refreshValues()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func showAndRefresh() {
        refreshValues()
        window?.center()
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        var y: CGFloat = 285

        // Section 1: Shortcut
        let shortcutTitle = NSTextField(labelWithString: "截图快捷键：")
        shortcutTitle.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        shortcutTitle.frame = NSRect(x: 24, y: y, width: 110, height: 22)
        contentView.addSubview(shortcutTitle)

        shortcutButton.frame = NSRect(x: 140, y: y - 3, width: 170, height: 28)
        shortcutButton.onRecorded = { [weak self] newConfig in
            guard let self else { return }
            self.hotKeyManager.update(newConfig)
            self.onHotKeyChanged(newConfig)
            self.refreshValues()
        }
        contentView.addSubview(shortcutButton)

        resetButton.frame = NSRect(x: 320, y: y - 3, width: 100, height: 28)
        resetButton.bezelStyle = .rounded
        resetButton.target = self
        resetButton.action = #selector(resetShortcut)
        contentView.addSubview(resetButton)

        y -= 44

        // Section 2: Launch at Login
        launchAtLoginCheckbox.frame = NSRect(x: 24, y: y, width: 260, height: 22)
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(toggleLaunchAtLogin)
        contentView.addSubview(launchAtLoginCheckbox)

        y -= 44

        // Section 3: Default Save Path
        let pathTitle = NSTextField(labelWithString: "默认保存目录：")
        pathTitle.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        pathTitle.frame = NSRect(x: 24, y: y, width: 110, height: 22)
        contentView.addSubview(pathTitle)

        savePathLabel.frame = NSRect(x: 140, y: y, width: 200, height: 20)
        savePathLabel.lineBreakMode = .byTruncatingMiddle
        savePathLabel.textColor = .secondaryLabelColor
        contentView.addSubview(savePathLabel)

        let chooseBtn = NSButton(title: "更改…", target: self, action: #selector(chooseSaveDirectory))
        chooseBtn.bezelStyle = .rounded
        chooseBtn.frame = NSRect(x: 348, y: y - 4, width: 72, height: 28)
        contentView.addSubview(chooseBtn)

        y -= 28
        let divider = NSBox(frame: NSRect(x: 24, y: y, width: 412, height: 1))
        divider.boxType = .separator
        contentView.addSubview(divider)

        y -= 34

        // Section 4: Permissions
        let permHeader = NSTextField(labelWithString: "系统权限状态")
        permHeader.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        permHeader.frame = NSRect(x: 24, y: y, width: 160, height: 20)
        contentView.addSubview(permHeader)

        y -= 32
        screenPermLabel.frame = NSRect(x: 24, y: y, width: 295, height: 20)
        contentView.addSubview(screenPermLabel)

        let openScreenBtn = NSButton(title: "打开设置", target: self, action: #selector(openScreenSettings))
        openScreenBtn.bezelStyle = .rounded
        openScreenBtn.frame = NSRect(x: 332, y: y - 4, width: 88, height: 26)
        contentView.addSubview(openScreenBtn)

        y -= 36
        axPermLabel.frame = NSRect(x: 24, y: y, width: 295, height: 32)
        axPermLabel.maximumNumberOfLines = 2
        contentView.addSubview(axPermLabel)

        let openAxBtn = NSButton(title: "打开设置", target: self, action: #selector(openAccessibilitySettings))
        openAxBtn.bezelStyle = .rounded
        openAxBtn.frame = NSRect(x: 332, y: y + 2, width: 88, height: 26)
        contentView.addSubview(openAxBtn)

        y -= 34
        let tip = NSTextField(labelWithString: "提示：若重编译后“屏幕录制”失效，可在钥匙串建立自签名证书以固定签名。")
        tip.font = NSFont.systemFont(ofSize: 11)
        tip.textColor = .tertiaryLabelColor
        tip.frame = NSRect(x: 24, y: y, width: 412, height: 16)
        contentView.addSubview(tip)
    }

    public func refreshValues() {
        shortcutButton.updateDisplayedShortcut(hotKeyManager.config.displayString)
        launchAtLoginCheckbox.state = (SMAppService.mainApp.status == .enabled) ? .on : .off

        let savedPath = Self.currentDefaultSaveDirectory().path
        savePathLabel.stringValue = savedPath

        let hasScreen = ScreenCaptureService.hasScreenCapturePermission()
        screenPermLabel.stringValue = hasScreen
            ? "屏幕录制权限：✅ 已授权"
            : "屏幕录制权限：⚠️ 未授权（截图必需）"

        let hasAx = AXIsProcessTrusted()
        axPermLabel.stringValue = hasAx
            ? "辅助功能权限：✅ 已授权（支持 Fn 快捷键）"
            : "辅助功能权限：ℹ️ 未开启（仅 Fn 快捷键需要）"
    }

    public static func currentDefaultSaveDirectory() -> URL {
        if let saved = UserDefaults.standard.string(forKey: saveDirectoryDefaultsKey) {
            return URL(fileURLWithPath: saved)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
    }

    @objc private func resetShortcut() {
        hotKeyManager.update(.defaultConfig)
        onHotKeyChanged(.defaultConfig)
        refreshValues()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if launchAtLoginCheckbox.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginCheckbox.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        }
    }

    @objc private func chooseSaveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = Self.currentDefaultSaveDirectory()
        if panel.runModal() == .OK, let url = panel.url {
            UserDefaults.standard.set(url.path, forKey: Self.saveDirectoryDefaultsKey)
            refreshValues()
        }
    }

    @objc private func openScreenSettings() {
        ScreenCaptureService.openScreenRecordingSettings()
    }

    @objc private func openAccessibilitySettings() {
        ScreenCaptureService.openAccessibilitySettings()
    }
}

// MARK: - Interactive Shortcut Recorder Control

private final class ShortcutRecorderButton: NSButton {
    var onRecorded: ((HotKeyConfig) -> Void)?
    private var isRecording = false
    private var currentTitle = "Fn⌘A"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        target = self
        action = #selector(toggleRecording)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    func updateDisplayedShortcut(_ str: String) {
        currentTitle = str
        isRecording = false
        title = str
    }

    @objc private func toggleRecording() {
        isRecording.toggle()
        if isRecording {
            title = "请按下新快捷键…"
            window?.makeFirstResponder(self)
        } else {
            title = currentTitle
        }
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }

        if event.keyCode == 53 { // Esc cancels recording
            isRecording = false
            title = currentTitle
            return
        }

        let flags = event.modifierFlags.intersection([.function, .command, .option, .shift, .control])
        let carbonMods = HotKeyConfig.cocoaFlagsToCarbon(flags)
        let useFn = flags.contains(.function)
        guard carbonMods != 0 || useFn else {
            NSSound.beep()
            return
        }

        let newConfig = HotKeyConfig(
            keyCode: UInt32(event.keyCode),
            carbonModifiers: carbonMods,
            useFnModifier: useFn
        )
        isRecording = false
        currentTitle = newConfig.displayString
        title = currentTitle
        onRecorded?(newConfig)
    }
}
