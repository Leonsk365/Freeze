import AppKit

@MainActor
public final class MenuBarController: NSObject {
    public var onStartCapture: (() -> Void)?
    public var onCloseAllPins: (() -> Void)?
    public var onOpenPreferences: (() -> Void)?
    public var onShowAbout: (() -> Void)?
    public var onQuit: (() -> Void)?

    private let statusItem: NSStatusItem
    private let captureItem = NSMenuItem(title: "截图", action: #selector(handleCapture), keyEquivalent: "")
    private let closePinsItem = NSMenuItem(title: "关闭所有钉图", action: #selector(handleCloseAllPins), keyEquivalent: "")

    public init(initialHotKey: HotKeyConfig) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            button.image = ToolbarIcons.menuBarIcon()
            button.toolTip = "Freeze 截图 (\(initialHotKey.displayString))"
        }

        let menu = NSMenu()
        captureItem.target = self
        menu.addItem(captureItem)

        closePinsItem.target = self
        closePinsItem.isHidden = true
        menu.addItem(closePinsItem)

        menu.addItem(.separator())

        let prefsItem = NSMenuItem(title: "偏好设置…", action: #selector(handlePreferences), keyEquivalent: ",")
        prefsItem.target = self
        menu.addItem(prefsItem)

        let aboutItem = NSMenuItem(title: "关于 Freeze", action: #selector(handleAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 Freeze", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        updateHotKeyDisplay(initialHotKey)
    }

    public func updateHotKeyDisplay(_ config: HotKeyConfig) {
        captureItem.title = "截图  (\(config.displayString))"
        statusItem.button?.toolTip = "Freeze 截图 (\(config.displayString))"
    }

    public func updatePinCount(_ count: Int) {
        if count > 0 {
            closePinsItem.isHidden = false
            closePinsItem.title = "关闭所有钉图 (\(count))"
        } else {
            closePinsItem.isHidden = true
        }
    }

    @objc private func handleCapture() { onStartCapture?() }
    @objc private func handleCloseAllPins() { onCloseAllPins?() }
    @objc private func handlePreferences() { onOpenPreferences?() }
    @objc private func handleAbout() { onShowAbout?() }
    @objc private func handleQuit() { onQuit?() }
}
