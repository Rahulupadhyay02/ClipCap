import AppKit
import ClipCapCore
import SwiftUI
import UniformTypeIdentifiers

/// Backing state for the Settings window.
@MainActor
final class SettingsModel: ObservableObject {
    let store: ClipStore
    let updater: Updater

    @Published var hotkeyExcludedApps: [String] {
        didSet { Preferences.hotkeyExcludedBundleIDs = hotkeyExcludedApps }
    }
    @Published var ignoredApps: [String] {
        didSet { Preferences.ignoredAppBundleIDs = ignoredApps }
    }
    @Published private(set) var combo: KeyCombo
    @Published var hotkeyError: String?
    @Published private(set) var launchAtLogin: Bool
    @Published var launchAtLoginError: String?
    @Published private(set) var accessibilityGranted: Bool
    @Published private(set) var autoDeleteHours: Int
    @Published private(set) var autoDeleteIncludesPinned: Bool
    @Published private(set) var requireAuthentication: Bool
    @Published private(set) var authenticationError: String?

    /// Notifies the app that the shortcut changed (to refresh the menu).
    var onHotkeyChanged: (() -> Void)?

    init(store: ClipStore, updater: Updater) {
        self.store = store
        self.updater = updater
        self.hotkeyExcludedApps = Preferences.hotkeyExcludedBundleIDs
        self.ignoredApps = Preferences.ignoredAppBundleIDs
        self.combo = HotKeyManager.shared.combo
        self.launchAtLogin = LaunchAtLogin.isEnabled
        self.accessibilityGranted = Accessibility.isTrusted
        self.autoDeleteHours = Preferences.autoDeleteHours
        self.autoDeleteIncludesPinned = Preferences.autoDeleteIncludesPinned
        self.requireAuthentication = Preferences.requireAuthentication
    }

    func refresh() {
        hotkeyExcludedApps = Preferences.hotkeyExcludedBundleIDs
        ignoredApps = Preferences.ignoredAppBundleIDs
        combo = HotKeyManager.shared.combo
        launchAtLogin = LaunchAtLogin.isEnabled
        accessibilityGranted = Accessibility.isTrusted
        autoDeleteHours = Preferences.autoDeleteHours
        autoDeleteIncludesPinned = Preferences.autoDeleteIncludesPinned
        requireAuthentication = Preferences.requireAuthentication
    }

    func refreshAccessibility() {
        let granted = Accessibility.isTrusted
        if granted != accessibilityGranted { accessibilityGranted = granted }
    }

    // MARK: Launch at login

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.setEnabled(enabled)
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = "macOS couldn't change this: \(error.localizedDescription)"
        }
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    // MARK: Shortcut

    func setHotkey(_ newCombo: KeyCombo) {
        let previous = HotKeyManager.shared.combo
        if HotKeyManager.shared.configure(newCombo) {
            newCombo.save()
            combo = newCombo
            hotkeyError = nil
        } else {
            HotKeyManager.shared.configure(previous)
            combo = previous
            hotkeyError = "\(newCombo.displayString) is already used by another app. Try a different shortcut."
        }
        onHotkeyChanged?()
    }

    func resetHotkey() {
        setHotkey(.default)
    }

    // MARK: History

    func confirmClearHistory() {
        if Self.confirm(
            "Clear unpinned history?",
            detail: "All clips except pinned ones will be deleted. This can't be undone.",
            button: "Clear History"
        ) {
            store.clearUnpinned()
        }
    }

    func confirmDeleteLastHour() {
        let start = Date().addingTimeInterval(-3_600)
        if Self.confirm(
            "Delete the last hour?",
            detail: "Clips you copied or pasted in the last hour will be deleted, except pinned ones. This can't be undone.",
            button: "Delete"
        ) {
            store.deleteUnpinned(since: start)
        }
    }

    /// Saves the auto-delete setting. Asks first when it would delete clips right away.
    /// Returns `false` if the user backed out.
    @discardableResult
    func setAutoDelete(hours: Int, includesPinned: Bool) -> Bool {
        let count = store.expiredCount(hours: hours, includePinned: includesPinned)
        if count > 0 {
            let clips = count == 1 ? "1 clip is" : "\(count) clips are"
            guard Self.confirm(
                "Delete older clips now?",
                detail: "\(clips) already older than \(AutoDeleteOption.title(hours: hours)) and will be deleted. This can't be undone.",
                button: "Delete and Turn On"
            ) else {
                // Redraw, so the control goes back to the saved value.
                objectWillChange.send()
                return false
            }
        }
        autoDeleteHours = hours
        autoDeleteIncludesPinned = includesPinned
        Preferences.autoDeleteIncludesPinned = includesPinned
        Preferences.autoDeleteHours = hours
        return true
    }

    private static func confirm(_ message: String, detail: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.alertStyle = .warning
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Touch ID

    /// Turning the lock on or off both need Touch ID or the Mac password:
    /// "on" proves it works on this Mac, "off" keeps others from removing it.
    func setRequireAuthentication(_ enabled: Bool) {
        authenticationError = nil
        let reason = enabled ? "lock your clipboard history" : "stop locking your clipboard history"
        HistoryLock.shared.authenticate(reason: reason) { [weak self] success, message in
            guard let self else { return }
            if success {
                Preferences.requireAuthentication = enabled
            } else {
                self.authenticationError = message
            }
            self.requireAuthentication = Preferences.requireAuthentication
        }
    }

    func revealDataFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([ClipStore.supportDirectory()])
    }

    // MARK: App lists

    /// Lets the user pick one or more apps and returns their bundle IDs.
    static func pickApps() -> [String] {
        let panel = NSOpenPanel()
        panel.title = "Choose Apps"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return [] }
        return panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
    }
}

/// The auto-delete times offered in Settings.
enum AutoDeleteOption {
    static let presets = [0, 1, 8, 24, 168, 720]

    static func title(hours: Int) -> String {
        switch hours {
        case ...0: return "Never"
        case 1: return "1 hour"
        case 168, 720: return "\(hours / 24) days"
        default: return "\(hours) hours"
        }
    }
}

/// Resolves a bundle identifier to a display name and icon.
struct AppInfo {
    let bundleID: String
    let name: String
    let icon: NSImage?

    init(bundleID: String) {
        self.bundleID = bundleID
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let bundle = Bundle(url: url)
            name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            name = bundleID
            icon = nil
        }
    }
}
