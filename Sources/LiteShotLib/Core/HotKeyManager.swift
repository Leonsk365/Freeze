import AppKit
import Carbon

/// Persistent global hotkey configuration supporting both Carbon shortcuts and Fn-modified shortcuts.
public struct HotKeyConfig: Codable, Equatable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32
    public var useFnModifier: Bool

    public static let defaultConfig = HotKeyConfig(
        keyCode: UInt32(kVK_ANSI_A),
        carbonModifiers: UInt32(cmdKey),
        useFnModifier: true
    )

    public init(keyCode: UInt32, carbonModifiers: UInt32, useFnModifier: Bool = false) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.useFnModifier = useFnModifier
    }

    private enum CodingKeys: String, CodingKey {
        case keyCode
        case carbonModifiers
        case useFnModifier
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.keyCode = try container.decode(UInt32.self, forKey: .keyCode)
        self.carbonModifiers = try container.decode(UInt32.self, forKey: .carbonModifiers)
        self.useFnModifier = try container.decodeIfPresent(Bool.self, forKey: .useFnModifier) ?? false
    }

    /// Human-readable macOS shortcut string such as "Fn⌘A" or "⌥⌘A".
    public var displayString: String {
        var parts = ""
        if useFnModifier { parts += "Fn" }
        if carbonModifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        parts += Self.keyCodeToString(keyCode)
        return parts
    }

    /// Converts AppKit `NSEvent.ModifierFlags` to Carbon modifier flags.
    public static func cocoaFlagsToCarbon(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    /// Converts configuration back to AppKit `NSEvent.ModifierFlags`.
    public var cocoaModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if useFnModifier { flags.insert(.function) }
        if carbonModifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if carbonModifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if carbonModifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if carbonModifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        return flags
    }

    public func matches(cgEventFlags: CGEventFlags, keyCode: Int64) -> Bool {
        guard UInt32(keyCode) == self.keyCode else { return false }

        let relevantMask: CGEventFlags = [
            .maskSecondaryFn,
            .maskCommand,
            .maskAlternate,
            .maskShift,
            .maskControl
        ]
        var expected: CGEventFlags = []
        if useFnModifier { expected.insert(.maskSecondaryFn) }
        if carbonModifiers & UInt32(cmdKey) != 0 { expected.insert(.maskCommand) }
        if carbonModifiers & UInt32(optionKey) != 0 { expected.insert(.maskAlternate) }
        if carbonModifiers & UInt32(shiftKey) != 0 { expected.insert(.maskShift) }
        if carbonModifiers & UInt32(controlKey) != 0 { expected.insert(.maskControl) }

        return cgEventFlags.intersection(relevantMask) == expected
    }

    public func matches(cocoaFlags: NSEvent.ModifierFlags, keyCode: UInt16) -> Bool {
        guard UInt32(keyCode) == self.keyCode else { return false }
        let relevant: NSEvent.ModifierFlags = [.function, .command, .option, .shift, .control]
        return cocoaFlags.intersection(relevant) == cocoaModifiers
    }

    public static func keyCodeToString(_ keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Grave: return "`"
        case kVK_Space: return "Space"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key(\(keyCode))"
        }
    }
}

/// Manages global hotkey registration via Carbon (standard modifiers) or CGEventTap (Fn modifier).
public final class HotKeyManager {
    public static let defaultsKey = "LiteShot.HotKeyConfig"

    private static let signature: OSType = 0x4C534854 // "LSHT"
    private static let hotKeyIDValue: UInt32 = 1

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var accessibilityRetryTimer: Timer?

    private let defaults: UserDefaults

    public private(set) var config: HotKeyConfig
    public var onHotKeyPressed: (() -> Void)?

    public var needsAccessibilityForCurrentHotKey: Bool {
        config.useFnModifier && eventTap == nil
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.config = Self.loadConfig(from: defaults)
    }

    deinit {
        unregister()
    }

    @discardableResult
    public func register() -> Bool {
        unregister()

        if config.useFnModifier {
            return registerFnHotKey()
        } else {
            return registerCarbonHotKey()
        }
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
            self.eventTap = nil
        }
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        accessibilityRetryTimer?.invalidate()
        accessibilityRetryTimer = nil
    }

    /// Updates and persists a new hotkey configuration, then re-registers it.
    @discardableResult
    public func update(_ newConfig: HotKeyConfig) -> Bool {
        config = newConfig
        Self.saveConfig(newConfig, to: defaults)
        return register()
    }

    public static func saveConfig(_ config: HotKeyConfig, to defaults: UserDefaults = .standard) {
        if let encoded = try? JSONEncoder().encode(config) {
            defaults.set(encoded, forKey: defaultsKey)
        }
    }

    public static func loadConfig(from defaults: UserDefaults = .standard) -> HotKeyConfig {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(HotKeyConfig.self, from: data) else {
            return .defaultConfig
        }
        return decoded
    }

    // MARK: - Carbon Registration (non-Fn shortcuts)

    private func registerCarbonHotKey() -> Bool {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, hotKeyID.id == HotKeyManager.hotKeyIDValue else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    manager.onHotKeyPressed?()
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )

        guard handlerStatus == noErr else { return false }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.hotKeyIDValue)
        let registerStatus = RegisterEventHotKey(
            config.keyCode,
            config.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if registerStatus != noErr {
            unregister()
            return false
        }
        return true
    }

    // MARK: - CGEventTap Registration (Fn shortcuts with event swallowing)

    private func registerFnHotKey() -> Bool {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        if let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo -> Unmanaged<CGEvent>? in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userInfo).takeUnretainedValue()

                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let activeTap = manager.eventTap {
                        CGEvent.tapEnable(tap: activeTap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }

                guard type == .keyDown else {
                    return Unmanaged.passUnretained(event)
                }

                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                if manager.config.matches(cgEventFlags: event.flags, keyCode: keyCode) {
                    DispatchQueue.main.async {
                        manager.onHotKeyPressed?()
                    }
                    return nil
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) {
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            self.eventTap = tap
            self.runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            return true
        }

        // Accessibility not yet granted: install NSEvent fallback + poll until Accessibility is enabled.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return }
            if self.config.matches(cocoaFlags: event.modifierFlags, keyCode: event.keyCode) {
                DispatchQueue.main.async {
                    self.onHotKeyPressed?()
                }
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.config.matches(cocoaFlags: event.modifierFlags, keyCode: event.keyCode) {
                DispatchQueue.main.async {
                    self.onHotKeyPressed?()
                }
                return nil
            }
            return event
        }

        accessibilityRetryTimer = Timer.scheduledTimer(
            timeInterval: 1.5,
            target: self,
            selector: #selector(checkAccessibilityAndUpgrade),
            userInfo: nil,
            repeats: true
        )
        return false
    }

    @objc private func checkAccessibilityAndUpgrade() {
        guard config.useFnModifier, eventTap == nil else {
            accessibilityRetryTimer?.invalidate()
            accessibilityRetryTimer = nil
            return
        }
        if AXIsProcessTrusted() {
            _ = register()
        }
    }
}
