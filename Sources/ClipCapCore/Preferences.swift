import Foundation

/// UserDefaults keys and typed accessors. SwiftUI views bind to the same keys
/// with `@AppStorage`, so both stay in sync automatically.
public enum PrefKey {
    public static let historyLimit = "historyLimit"
    public static let autoPaste = "autoPaste"
    public static let pastePlainByDefault = "pastePlainByDefault"
    public static let ignorePasswordManagers = "ignorePasswordManagers"
    public static let ignoredAppBundleIDs = "ignoredAppBundleIDs"
    public static let hotkeyExcludedBundleIDs = "hotkeyExcludedBundleIDs"
    public static let monitoringPaused = "monitoringPaused"
    public static let pinnedOnTop = "pinnedOnTop"
    public static let hotkeyKeyCode = "hotkeyKeyCode"
    public static let hotkeyModifiers = "hotkeyModifiers"
    public static let panelPosition = "panelPosition"
    public static let hasCompletedOnboarding = "hasCompletedOnboarding"
    public static let autoDeleteHours = "autoDeleteHours"
    public static let autoDeleteIncludesPinned = "autoDeleteIncludesPinned"
    public static let clearOnQuit = "clearOnQuit"
    public static let clearOnLock = "clearOnLock"
    public static let saveText = "saveText"
    public static let saveImages = "saveImages"
    public static let saveFiles = "saveFiles"
    public static let skipSensitiveText = "skipSensitiveText"
    public static let requireAuthentication = "requireAuthentication"
}

public enum PanelPosition: String, CaseIterable, Sendable {
    case textCursor
    case mouse
    case center

    public var title: String {
        switch self {
        case .textCursor: return "Near the text cursor"
        case .mouse: return "Near the mouse pointer"
        case .center: return "Center of the screen"
        }
    }
}

public enum Preferences {
    /// Default shortcut: Control + V. keyCode 9 = kVK_ANSI_V, 0x1000 = Carbon `controlKey`.
    public static let defaultHotkeyKeyCode = 9
    public static let defaultHotkeyModifiers = 0x1000

    public static let historyLimitRange = 50...1000
    /// Custom auto-delete times: one hour to one year.
    public static let autoDeleteHoursRange = 1...8760

    public static func registerDefaults(_ defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            PrefKey.historyLimit: 200,
            PrefKey.autoPaste: true,
            PrefKey.pastePlainByDefault: false,
            PrefKey.ignorePasswordManagers: true,
            PrefKey.ignoredAppBundleIDs: [String](),
            PrefKey.hotkeyExcludedBundleIDs: [String](),
            PrefKey.monitoringPaused: false,
            PrefKey.pinnedOnTop: false,
            PrefKey.hotkeyKeyCode: defaultHotkeyKeyCode,
            PrefKey.hotkeyModifiers: defaultHotkeyModifiers,
            PrefKey.panelPosition: PanelPosition.textCursor.rawValue,
            PrefKey.hasCompletedOnboarding: false,
            // 0 = never, so updating ClipCap never deletes anyone's history.
            PrefKey.autoDeleteHours: 0,
            PrefKey.autoDeleteIncludesPinned: false,
            PrefKey.clearOnQuit: false,
            PrefKey.clearOnLock: false,
            PrefKey.saveText: true,
            PrefKey.saveImages: true,
            PrefKey.saveFiles: true,
            PrefKey.skipSensitiveText: true,
            PrefKey.requireAuthentication: false,
        ])
    }

    private static var d: UserDefaults { .standard }

    public static var historyLimit: Int {
        get {
            let value = d.integer(forKey: PrefKey.historyLimit)
            return min(max(value, historyLimitRange.lowerBound), historyLimitRange.upperBound)
        }
        set { d.set(newValue, forKey: PrefKey.historyLimit) }
    }

    public static var autoPaste: Bool {
        get { d.bool(forKey: PrefKey.autoPaste) }
        set { d.set(newValue, forKey: PrefKey.autoPaste) }
    }

    public static var pastePlainByDefault: Bool {
        get { d.bool(forKey: PrefKey.pastePlainByDefault) }
        set { d.set(newValue, forKey: PrefKey.pastePlainByDefault) }
    }

    public static var ignorePasswordManagers: Bool {
        get { d.bool(forKey: PrefKey.ignorePasswordManagers) }
        set { d.set(newValue, forKey: PrefKey.ignorePasswordManagers) }
    }

    public static var ignoredAppBundleIDs: [String] {
        get { d.stringArray(forKey: PrefKey.ignoredAppBundleIDs) ?? [] }
        set { d.set(newValue, forKey: PrefKey.ignoredAppBundleIDs) }
    }

    public static var hotkeyExcludedBundleIDs: [String] {
        get { d.stringArray(forKey: PrefKey.hotkeyExcludedBundleIDs) ?? [] }
        set { d.set(newValue, forKey: PrefKey.hotkeyExcludedBundleIDs) }
    }

    public static var monitoringPaused: Bool {
        get { d.bool(forKey: PrefKey.monitoringPaused) }
        set { d.set(newValue, forKey: PrefKey.monitoringPaused) }
    }

    public static var pinnedOnTop: Bool {
        get { d.bool(forKey: PrefKey.pinnedOnTop) }
        set { d.set(newValue, forKey: PrefKey.pinnedOnTop) }
    }

    public static var hotkeyKeyCode: Int {
        get { d.integer(forKey: PrefKey.hotkeyKeyCode) }
        set { d.set(newValue, forKey: PrefKey.hotkeyKeyCode) }
    }

    public static var hotkeyModifiers: Int {
        get { d.integer(forKey: PrefKey.hotkeyModifiers) }
        set { d.set(newValue, forKey: PrefKey.hotkeyModifiers) }
    }

    public static var panelPosition: PanelPosition {
        get { PanelPosition(rawValue: d.string(forKey: PrefKey.panelPosition) ?? "") ?? .textCursor }
        set { d.set(newValue.rawValue, forKey: PrefKey.panelPosition) }
    }

    public static var hasCompletedOnboarding: Bool {
        get { d.bool(forKey: PrefKey.hasCompletedOnboarding) }
        set { d.set(newValue, forKey: PrefKey.hasCompletedOnboarding) }
    }

    // MARK: Auto-delete

    /// Hours after which an unused clip is deleted. 0 means never.
    public static var autoDeleteHours: Int {
        get {
            let value = d.integer(forKey: PrefKey.autoDeleteHours)
            return value <= 0 ? 0 : min(value, autoDeleteHoursRange.upperBound)
        }
        set { d.set(newValue, forKey: PrefKey.autoDeleteHours) }
    }

    public static var autoDeleteIncludesPinned: Bool {
        get { d.bool(forKey: PrefKey.autoDeleteIncludesPinned) }
        set { d.set(newValue, forKey: PrefKey.autoDeleteIncludesPinned) }
    }

    /// Clips last used before this date have expired. `nil` when auto-delete is off.
    public static func expiryCutoff(hours: Int = Preferences.autoDeleteHours, now: Date = Date()) -> Date? {
        hours > 0 ? now.addingTimeInterval(-Double(hours) * 3_600) : nil
    }

    public static var clearOnQuit: Bool {
        get { d.bool(forKey: PrefKey.clearOnQuit) }
        set { d.set(newValue, forKey: PrefKey.clearOnQuit) }
    }

    public static var clearOnLock: Bool {
        get { d.bool(forKey: PrefKey.clearOnLock) }
        set { d.set(newValue, forKey: PrefKey.clearOnLock) }
    }

    // MARK: What may be saved

    public static var saveText: Bool {
        get { d.bool(forKey: PrefKey.saveText) }
        set { d.set(newValue, forKey: PrefKey.saveText) }
    }

    public static var saveImages: Bool {
        get { d.bool(forKey: PrefKey.saveImages) }
        set { d.set(newValue, forKey: PrefKey.saveImages) }
    }

    public static var saveFiles: Bool {
        get { d.bool(forKey: PrefKey.saveFiles) }
        set { d.set(newValue, forKey: PrefKey.saveFiles) }
    }

    public static var skipSensitiveText: Bool {
        get { d.bool(forKey: PrefKey.skipSensitiveText) }
        set { d.set(newValue, forKey: PrefKey.skipSensitiveText) }
    }

    /// Ask for Touch ID or the Mac password before showing the history.
    public static var requireAuthentication: Bool {
        get { d.bool(forKey: PrefKey.requireAuthentication) }
        set { d.set(newValue, forKey: PrefKey.requireAuthentication) }
    }
}
