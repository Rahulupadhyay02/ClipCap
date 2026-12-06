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
    }

    func refresh() {
        hotkeyExcludedApps = Preferences.hotkeyExcludedBundleIDs
        ignoredApps = Preferences.ignoredAppBundleIDs
        combo = HotKeyManager.shared.combo
        launchAtLogin = LaunchAtLogin.isEnabled
        accessibilityGranted = Accessibility.isTrusted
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
        let alert = NSAlert()
        alert.messageText = "Clear unpinned history?"
        alert.informativeText = "All clips except pinned ones will be deleted. This can't be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Clear History")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            store.clearUnpinned()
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
