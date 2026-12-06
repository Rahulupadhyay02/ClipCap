import AppKit
import Carbon.HIToolbox

/// Registers the global shortcut (default ⌃V) with the Carbon Event Manager.
///
/// `RegisterEventHotKey` is the most reliable system-wide hotkey API on macOS:
/// it needs no Accessibility permission and works in every app and Space.
final class HotKeyManager {
    static let shared = HotKeyManager()

    /// Four-char code "CCAP" identifying our hotkey.
    private static let signature: OSType = 0x4343_4150

    /// Called on the main thread when the shortcut is pressed.
    var onPress: (() -> Void)?

    private(set) var combo = KeyCombo.default
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var isSuspended = false
    private var isDisabledForFrontmostApp = false

    private init() {}

    /// Sets a new shortcut. Returns `false` if macOS refused it (e.g. it is
    /// already taken by another app).
    @discardableResult
    func configure(_ combo: KeyCombo) -> Bool {
        self.combo = combo
        return refresh()
    }

    /// Temporarily releases the shortcut (while recording a new one).
    func setSuspended(_ suspended: Bool) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        refresh()
    }

    /// Releases the shortcut while an excluded app (e.g. Terminal) is frontmost,
    /// so that app receives ⌃V normally.
    func setDisabledForFrontmostApp(_ disabled: Bool) {
        guard disabled != isDisabledForFrontmostApp else { return }
        isDisabledForFrontmostApp = disabled
        refresh()
    }

    var isRegistered: Bool { hotKeyRef != nil }

    @discardableResult
    private func refresh() -> Bool {
        unregister()
        guard !isSuspended, !isDisabledForFrontmostApp else { return true }
        installHandlerIfNeeded()

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            NSLog("ClipCap: could not register hotkey \(combo.displayString) (status \(status))")
            return false
        }
        hotKeyRef = ref
        return true
    }

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return OSStatus(eventNotHandledErr) }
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
                guard status == noErr, hotKeyID.signature == HotKeyManager.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                DispatchQueue.main.async {
                    HotKeyManager.shared.onPress?()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &handlerRef
        )
    }
}

/// A keyboard shortcut: a virtual key code plus Carbon modifier flags.
struct KeyCombo: Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let `default` = KeyCombo(
        keyCode: UInt32(kVK_ANSI_V),
        carbonModifiers: UInt32(controlKey)
    )

    static func fromPreferences() -> KeyCombo {
        let code = UserDefaults.standard.integer(forKey: "hotkeyKeyCode")
        let mods = UserDefaults.standard.integer(forKey: "hotkeyModifiers")
        guard code >= 0, mods > 0 || KeyCombo.isFunctionKey(UInt32(code)) else { return .default }
        return KeyCombo(keyCode: UInt32(code), carbonModifiers: UInt32(mods))
    }

    func save() {
        UserDefaults.standard.set(Int(keyCode), forKey: "hotkeyKeyCode")
        UserDefaults.standard.set(Int(carbonModifiers), forKey: "hotkeyModifiers")
    }

    /// Converts Cocoa modifier flags to Carbon modifier flags.
    static func carbonFlags(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }

    var displayString: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + KeyCombo.keyName(for: keyCode)
    }

    /// Spoken-style description, e.g. "Control + V".
    var longDisplayString: String {
        var parts: [String] = []
        if carbonModifiers & UInt32(controlKey) != 0 { parts.append("Control") }
        if carbonModifiers & UInt32(optionKey) != 0 { parts.append("Option") }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts.append("Shift") }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts.append("Command") }
        parts.append(KeyCombo.keyName(for: keyCode))
        return parts.joined(separator: " + ")
    }

    static let functionKeyCodes: Set<UInt32> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    static func isFunctionKey(_ code: UInt32) -> Bool { functionKeyCodes.contains(code) }

    static func keyName(for code: UInt32) -> String {
        let names: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
            20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
            29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J",
            39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
            50: "`", 36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 117: "⌦",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
            100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13",
            107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        ]
        return names[code] ?? "Key \(code)"
    }
}
