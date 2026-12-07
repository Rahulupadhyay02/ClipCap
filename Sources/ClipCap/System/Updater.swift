import AppKit
import ServiceManagement
import Sparkle

/// Thin wrapper around Sparkle.
///
/// Sparkle only starts when the app bundle's Info.plist contains a real
/// `SUPublicEDKey` and `SUFeedURL`. Until the maintainer generates signing
/// keys (see docs/RELEASING.md), the updater stays dormant and never shows
/// errors to users.
final class Updater {
    private let controller: SPUStandardUpdaterController?

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let key = (info["SUPublicEDKey"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let feed = (info["SUFeedURL"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let isPlaceholder = key.hasPrefix("REPLACE") || key.hasPrefix("__")
        let isConfigured = !key.isEmpty && !isPlaceholder && !feed.isEmpty
        let isBundled = Bundle.main.bundleURL.pathExtension == "app"

        if isConfigured && isBundled {
            controller = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: nil,
                userDriverDelegate: nil
            )
        } else {
            controller = nil
        }
    }

    var isAvailable: Bool { controller != nil }

    func checkForUpdates() {
        guard let controller else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}

/// Launch at Login via the modern `SMAppService` API (macOS 13+).
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        }
    }
}
