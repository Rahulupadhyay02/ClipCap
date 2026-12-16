import AppKit
import ClipCapCore
import SwiftUI

@main
@MainActor
enum ClipCapMain {
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory) // menu bar utility: no Dock icon
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: ClipStore!
    private let monitor = ClipboardMonitor()
    private var panel: PanelController!
    private var statusItem: StatusItemController!
    private let updater = Updater()
    private var settingsModel: SettingsModel!
    private var settingsWindow: HostedWindowController<SettingsView>!
    private var onboardingWindow: HostedWindowController<OnboardingView>?
    private var lastHistoryLimit = 0
    private var lastAutoDelete = AutoDeleteSetting.current
    private var expiryTimer: Timer?

    private struct AutoDeleteSetting: Equatable {
        var hours: Int
        var includesPinned: Bool

        static var current: AutoDeleteSetting {
            AutoDeleteSetting(hours: Preferences.autoDeleteHours, includesPinned: Preferences.autoDeleteIncludesPinned)
        }
    }
    private var didPromptForAccessibilityThisSession = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if terminateIfAlreadyRunning() { return }

        Preferences.registerDefaults()
        installMainMenu()

        do {
            store = try ClipStore.makeDefault()
        } catch {
            let alert = NSAlert()
            alert.messageText = "ClipCap couldn't open its history database"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        // Also covers a crash, force quit or power cut since the last launch.
        if Preferences.clearOnQuit { store.clearUnpinnedNow() }
        store.load()
        lastHistoryLimit = Preferences.historyLimit
        startAutoDelete()

        // Clipboard capture
        monitor.isPaused = Preferences.monitoringPaused
        monitor.onChange = { [weak self] snapshot in
            self?.store.ingest(snapshot)
        }
        monitor.start()

        // Floating panel
        panel = PanelController(store: store, monitor: monitor)
        panel.onOpenSettings = { [weak self] in self?.showSettings() }
        panel.onNeedsAccessibility = { [weak self] in self?.handleMissingAccessibility() }

        // Global shortcut
        HotKeyManager.shared.onPress = { [weak self] in self?.panel.toggle() }
        if !HotKeyManager.shared.configure(KeyCombo.fromPreferences()) {
            HotKeyManager.shared.configure(.default)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(frontmostAppChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        updateHotkeyForFrontmostApp()

        // Settings
        let model = SettingsModel(store: store, updater: updater)
        model.onHotkeyChanged = { [weak self] in self?.statusItem.refresh() }
        settingsModel = model
        settingsWindow = HostedWindowController(title: "ClipCap Settings") {
            SettingsView(model: model)
        }

        // Menu bar
        statusItem = StatusItemController(updaterAvailable: updater.isAvailable)
        statusItem.onShowPanel = { [weak self] in self?.panel.show() }
        statusItem.onTogglePause = { Preferences.monitoringPaused.toggle() }
        statusItem.onClearHistory = { [weak self] in self?.confirmClearHistory() }
        statusItem.onDeleteLastHour = { [weak self] in self?.confirmDeleteLastHour() }
        statusItem.onOpenSettings = { [weak self] in self?.showSettings() }
        statusItem.onCheckForUpdates = { [weak self] in self?.updater.checkForUpdates() }
        statusItem.onAbout = { [weak self] in self?.showAbout() }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(defaultsChanged(_:)),
            name: UserDefaults.didChangeNotification,
            object: nil
        )

        if !Preferences.hasCompletedOnboarding {
            showOnboarding()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Launching ClipCap again (e.g. from Finder) opens Settings.
        showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        // `store` is still nil when a second copy of ClipCap quits itself.
        guard let store, Preferences.clearOnQuit else { return }
        monitor.stop()
        store.clearUnpinnedNow()
    }

    // MARK: Auto-delete and screen lock

    /// Checks for expired clips now, every minute, and after the Mac wakes.
    private func startAutoDelete() {
        lastAutoDelete = .current
        store.deleteExpired()

        let timer = Timer(timeInterval: 60, target: self, selector: #selector(deleteExpiredClips), userInfo: nil, repeats: true)
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        expiryTimer = timer

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(deleteExpiredClips),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(screenLocked),
            name: Notification.Name("com.apple.screenIsLocked"),
            object: nil
        )
    }

    @objc private func deleteExpiredClips() {
        store.deleteExpired()
    }

    @objc private func screenLocked() {
        HistoryLock.shared.lock()
        panel?.hide()
        if Preferences.clearOnLock { store.clearUnpinned() }
    }

    // MARK: Single instance

    private func terminateIfAlreadyRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        guard !others.isEmpty else { return false }
        NSApp.terminate(nil)
        return true
    }

    // MARK: Observers

    @objc private func frontmostAppChanged(_ notification: Notification) {
        updateHotkeyForFrontmostApp()
    }

    private func updateHotkeyForFrontmostApp() {
        let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let excluded = bundleID.map { Preferences.hotkeyExcludedBundleIDs.contains($0) } ?? false
        HotKeyManager.shared.setDisabledForFrontmostApp(excluded)
    }

    @objc private func defaultsChanged(_ notification: Notification) {
        monitor.isPaused = Preferences.monitoringPaused
        statusItem?.refresh()
        updateHotkeyForFrontmostApp()

        let limit = Preferences.historyLimit
        if limit != lastHistoryLimit {
            lastHistoryLimit = limit
            store.applyHistoryLimit(limit)
        }

        let autoDelete = AutoDeleteSetting.current
        if autoDelete != lastAutoDelete {
            lastAutoDelete = autoDelete
            store.deleteExpired()
        }
    }

    // MARK: Windows

    private func showSettings() {
        panel.hide()
        settingsWindow.show()
    }

    private func showOnboarding() {
        if onboardingWindow == nil {
            let shortcut = HotKeyManager.shared.combo.displayString
            let controller = HostedWindowController<OnboardingView>(
                title: "Welcome to ClipCap",
                transparentTitlebar: true
            ) { [weak self] in
                OnboardingView(shortcut: shortcut) {
                    self?.finishOnboarding()
                }
            }
            controller.onClose = {
                Preferences.hasCompletedOnboarding = true
            }
            onboardingWindow = controller
        }
        onboardingWindow?.show()
    }

    private func finishOnboarding() {
        Preferences.hasCompletedOnboarding = true
        onboardingWindow?.close()
        onboardingWindow = nil
    }

    /// Auto-paste needs Accessibility. The clip is already on the clipboard,
    /// so the user can still press ⌘V; we explain once per session.
    private func handleMissingAccessibility() {
        guard !didPromptForAccessibilityThisSession else { return }
        didPromptForAccessibilityThisSession = true
        showOnboarding()
    }

    private func confirmClearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        settingsModel.confirmClearHistory()
    }

    private func confirmDeleteLastHour() {
        NSApp.activate(ignoringOtherApps: true)
        settingsModel.confirmDeleteLastHour()
    }

    private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSAttributedString(
            string: "A fast, native, Windows-style clipboard history for macOS.\ngithub.com/Rahulupadhyay02/ClipCap",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    // MARK: Main menu

    /// ClipCap has no visible menu bar, but a main menu still provides the
    /// standard editing shortcuts (⌘C, ⌘V, ⌘A…) inside its windows.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About ClipCap", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide ClipCap", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit ClipCap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}
