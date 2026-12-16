import AppKit
import ClipCapCore

/// The menu bar icon and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let showItem = NSMenuItem(title: "Show Clipboard History", action: #selector(showPanel), keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "Pause Monitoring", action: #selector(togglePause), keyEquivalent: "")
    private let updatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkUpdates), keyEquivalent: "")

    var onShowPanel: (() -> Void)?
    var onTogglePause: (() -> Void)?
    var onClearHistory: (() -> Void)?
    var onDeleteLastHour: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onCheckForUpdates: (() -> Void)?
    var onAbout: (() -> Void)?

    private let updaterAvailable: Bool

    init(updaterAvailable: Bool) {
        self.updaterAvailable = updaterAvailable
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "ClipCap")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "ClipCap"
        }

        for item in [showItem, pauseItem, updatesItem] { item.target = self }
        menu.addItem(showItem)
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        menu.addItem(makeItem("Delete Last Hour…", #selector(deleteLastHour)))
        menu.addItem(makeItem("Clear Unpinned History…", #selector(clearHistory)))
        menu.addItem(.separator())
        let settings = makeItem("Settings…", #selector(openSettings))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(updatesItem)
        menu.addItem(makeItem("About ClipCap", #selector(about)))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit ClipCap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        menu.delegate = self
        statusItem.menu = menu
        refresh()
    }

    private func makeItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    /// Updates the pause checkmark, the shortcut hint and the dimmed icon.
    func refresh() {
        let paused = Preferences.monitoringPaused
        pauseItem.state = paused ? .on : .off
        showItem.title = "Show Clipboard History   \(HotKeyManager.shared.combo.displayString)"
        updatesItem.isHidden = !updaterAvailable
        statusItem.button?.appearsDisabled = paused
        statusItem.button?.toolTip = paused ? "ClipCap — monitoring paused" : "ClipCap"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
    }

    @objc private func showPanel() {
        // Let the menu finish closing before the panel takes focus.
        Task { @MainActor [weak self] in self?.onShowPanel?() }
    }

    @objc private func togglePause() { onTogglePause?() }
    @objc private func clearHistory() { onClearHistory?() }
    @objc private func deleteLastHour() { onDeleteLastHour?() }
    @objc private func openSettings() { onOpenSettings?() }
    @objc private func checkUpdates() { onCheckForUpdates?() }
    @objc private func about() { onAbout?() }
}
