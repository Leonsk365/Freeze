import AppKit
import Carbon

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hotKeyManager = HotKeyManager()
    private let pinManager = PinWindowManager()
    private var menuBarController: MenuBarController!
    private var preferencesController: PreferencesWindowController?

    private var activeOverlay: CaptureOverlayWindow?
    private var isStartingCapture = false
    private var previousFrontmostApp: NSRunningApplication?
    private var toastWindow: ToastPanel?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        menuBarController = MenuBarController(initialHotKey: hotKeyManager.config)
        menuBarController.onStartCapture = { [weak self] in
            self?.startCapture()
        }
        menuBarController.onCloseAllPins = { [weak self] in
            self?.pinManager.closeAll()
        }
        menuBarController.onOpenPreferences = { [weak self] in
            self?.openPreferences()
        }
        menuBarController.onShowAbout = { [weak self] in
            self?.showAbout()
        }
        menuBarController.onQuit = {
            NSApp.terminate(nil)
        }

        pinManager.onWindowCountChanged = { [weak self] count in
            self?.menuBarController.updatePinCount(count)
        }

        hotKeyManager.onHotKeyPressed = { [weak self] in
            self?.startCapture()
        }
        hotKeyManager.register()

        if !ScreenCaptureService.hasScreenCapturePermission() {
            ScreenCaptureService.requestScreenCapturePermission()
        } else if hotKeyManager.needsAccessibilityForCurrentHotKey {
            showFnHotKeyAccessibilityAlert()
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregister()
        activeOverlay?.dismissAndCleanup()
        pinManager.closeAll()
    }

    public func startCapture() {
        guard !isStartingCapture, activeOverlay == nil else {
            return
        }

        guard ScreenCaptureService.hasScreenCapturePermission() else {
            ScreenCaptureService.requestScreenCapturePermission()
            showPermissionAlert()
            return
        }

        isStartingCapture = true
        let frontApp = NSWorkspace.shared.frontmostApplication
        if frontApp?.processIdentifier != NSRunningApplication.current.processIdentifier {
            previousFrontmostApp = frontApp
        } else {
            previousFrontmostApp = nil
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isStartingCapture = false }

            do {
                let captured = try await ScreenCaptureService.captureScreenUnderCursor()
                let windows = WindowDetector.captureVisibleWindows(for: captured.screen)
                self.presentOverlay(with: captured, windows: windows)
            } catch ScreenCaptureError.permissionDenied {
                self.showPermissionAlert()
            } catch {
                self.showToast("截图启动失败：\(error.localizedDescription)")
            }
        }
    }

    private func presentOverlay(with captured: CapturedScreen, windows: [DetectedWindow]) {
        let overlay = CaptureOverlayWindow(capturedScreen: captured, windows: windows)

        overlay.onConfirm = { [weak self] image, scale in
            guard let self else { return }
            ScreenCaptureService.copyToClipboard(image, scale: scale)
            self.dismissOverlay(restoreFocus: true)
            self.showToast("已复制到剪贴板")
        }

        overlay.onSave = { [weak self] image in
            guard let self else { return }
            self.dismissOverlay(restoreFocus: false)
            self.presentSavePanel(for: image)
        }

        overlay.onPin = { [weak self] image, screenRect, scale in
            guard let self else { return }
            self.dismissOverlay(restoreFocus: true)
            self.pinImage(image, at: screenRect, scale: scale)
        }

        overlay.onCancel = { [weak self] in
            self?.dismissOverlay(restoreFocus: true)
        }

        overlay.onCopyColorHex = { [weak self] hex in
            self?.showToast("已复制色值 \(hex)")
        }

        activeOverlay = overlay
        overlay.present()
    }

    private func dismissOverlay(restoreFocus: Bool) {
        activeOverlay?.dismissAndCleanup()
        activeOverlay = nil
        if restoreFocus {
            previousFrontmostApp?.activate(options: [])
            previousFrontmostApp = nil
        }
    }

    private func pinImage(_ image: CGImage, at screenRect: CGRect, scale: CGFloat) {
        pinManager.pin(
            image: image,
            screenRect: screenRect,
            scale: scale,
            onSaveRequest: { [weak self] img in
                self?.presentSavePanel(for: img)
            },
            onCopyRequest: { img, sc in
                ScreenCaptureService.copyToClipboard(img, scale: sc)
            }
        )
    }

    private func presentSavePanel(for image: CGImage) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.directoryURL = PreferencesWindowController.currentDefaultSaveDirectory()

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        panel.nameFieldStringValue = "Freeze_\(formatter.string(from: Date())).png"

        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try ScreenCaptureService.savePNG(image, to: url)
                UserDefaults.standard.set(
                    url.deletingLastPathComponent().path,
                    forKey: PreferencesWindowController.saveDirectoryDefaultsKey
                )
                showToast("已保存：\(url.lastPathComponent)")
            } catch {
                showToast("保存失败：\(error.localizedDescription)")
            }
        }
        previousFrontmostApp?.activate(options: [])
        previousFrontmostApp = nil
    }

    private func openPreferences() {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController(hotKeyManager: hotKeyManager) { [weak self] newConfig in
                self?.menuBarController.updateHotKeyDisplay(newConfig)
            }
        }
        preferencesController?.showAndRefresh()
    }

    private func showAbout() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let alert = NSAlert()
        alert.messageText = "Freeze \(version)"
        alert.informativeText = """
        极致轻量的原生 macOS 微信风格截图工具。
        默认快捷键：\(hotKeyManager.config.displayString)
        • 支持窗口自动吸附、自由框选、像素放大镜
        • 支持矩形、圆、表情符号、箭头、画笔、马赛克、文字
        • 支持屏幕钉图、无损 PNG 导出与剪贴板输出
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "需要“屏幕录制”权限"
        alert.informativeText = "Freeze 需要获取“屏幕录制”权限以截取屏幕画面。请在系统设置中勾选 Freeze，完成后重新启动或再次触发截图。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            ScreenCaptureService.openScreenRecordingSettings()
        }
    }

    private func showFnHotKeyAccessibilityAlert() {
        let alert = NSAlert()
        alert.messageText = "全局快捷键 Fn + ⌘ + A 需要“辅助功能”权限"
        alert.informativeText = "macOS 拦截 Fn 组合键并防止触发当前应用“全选 (⌘A)”需要开启“辅助功能”权限。\n\n请在“系统设置 -> 隐私与安全性 -> 辅助功能”中允许 Freeze，开启后会自动立即生效（无需重启）。如需免辅助功能权限，也可在偏好设置中改为 ⌥⌘A 等快捷键。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            ScreenCaptureService.openAccessibilitySettings()
        }
    }

    private func showToast(_ message: String) {
        toastWindow?.orderOut(nil)
        let toast = ToastPanel(message: message)
        toastWindow = toast
        toast.showBriefly { [weak self, weak toast] in
            if self?.toastWindow === toast {
                self?.toastWindow = nil
            }
        }
    }
}

// MARK: - Lightweight Non-Activating Toast Banner

private final class ToastPanel: NSPanel {
    init(message: String) {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let textSize = (message as NSString).size(withAttributes: [.font: font])
        let width = min(420, ceil(textSize.width) + 32)
        let height: CGFloat = 36

        let screen = ScreenCaptureService.screenUnderCursor() ?? NSScreen.main
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let rect = NSRect(
            x: screenFrame.midX - width * 0.5,
            y: screenFrame.minY + 68,
            width: width,
            height: height
        )

        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let bg = NSView(frame: NSRect(origin: .zero, size: rect.size))
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 8
        bg.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.88).cgColor

        let label = NSTextField(labelWithString: message)
        label.font = font
        label.textColor = .white
        label.alignment = .center
        label.frame = NSRect(x: 12, y: 8, width: width - 24, height: 20)
        bg.addSubview(label)
        contentView = bg
    }

    func showBriefly(onComplete: @escaping () -> Void) {
        alphaValue = 0
        orderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            animator().alphaValue = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                self.animator().alphaValue = 0
            }, completionHandler: {
                self.orderOut(nil)
                onComplete()
            })
        }
    }
}
