import ClipCapCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        TabView {
            GeneralSettingsView(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
            HistorySettingsView(model: model)
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
            ShortcutSettingsView(model: model)
                .tabItem { Label("Shortcut", systemImage: "keyboard") }
            PrivacySettingsView(model: model)
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
            AboutSettingsView(model: model)
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .padding(.top, 10) // keeps the tabs clear of the title bar
        .frame(width: 560, height: 550)
        .onAppear { model.refresh() }
    }
}

// MARK: - General

private struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage(PrefKey.autoPaste) private var autoPaste = true
    @AppStorage(PrefKey.pastePlainByDefault) private var pastePlain = false
    @AppStorage(PrefKey.panelPosition) private var panelPosition = PanelPosition.textCursor.rawValue

    var body: some View {
        Form {
            Section {
                Toggle("Launch ClipCap at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                if let error = model.launchAtLoginError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                Picker("Open the panel", selection: $panelPosition) {
                    ForEach(PanelPosition.allCases, id: \.rawValue) { position in
                        Text(position.title).tag(position.rawValue)
                    }
                }
            }

            Section {
                Toggle("Paste automatically into the active app", isOn: $autoPaste)
                Toggle("Paste as plain text by default", isOn: $pastePlain)
                Text("Hold ⇧ Shift while pasting to do the opposite.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                AccessibilityStatusRow(granted: model.accessibilityGranted)
            }
        }
        .formStyle(.grouped)
        .task {
            while !Task.isCancelled {
                model.refreshAccessibility()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }
}

struct AccessibilityStatusRow: View {
    let granted: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: granted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? Color.green : Color.orange)
                .font(.system(size: 16))
            VStack(alignment: .leading, spacing: 2) {
                Text(granted ? "Accessibility access granted" : "Accessibility access needed for auto-paste")
                    .font(.system(size: 13, weight: .medium))
                Text(granted
                     ? "ClipCap can paste the item you pick straight into your app."
                     : "Without it, ClipCap copies the item and you press ⌘V yourself.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted {
                Button("Grant Access…") {
                    Accessibility.requestPermissionPrompt()
                    Accessibility.openSystemSettings()
                }
            }
        }
    }
}

// MARK: - History

private struct HistorySettingsView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage(PrefKey.historyLimit) private var historyLimit = 200
    @AppStorage(PrefKey.pinnedOnTop) private var pinnedOnTop = false
    @AppStorage(PrefKey.clearOnQuit) private var clearOnQuit = false
    @AppStorage(PrefKey.clearOnLock) private var clearOnLock = false

    private let limits = [50, 100, 200, 300, 500, 1000]

    var body: some View {
        Form {
            Section {
                Picker("Keep up to", selection: $historyLimit) {
                    ForEach(limits, id: \.self) { Text("\($0) items").tag($0) }
                }
                Toggle("Show pinned items at the top", isOn: $pinnedOnTop)
            }

            Section {
                AutoDeletePicker(model: model)
                Toggle("Also delete pinned items", isOn: Binding(
                    get: { model.autoDeleteIncludesPinned },
                    set: { model.setAutoDelete(hours: model.autoDeleteHours, includesPinned: $0) }
                ))
                .disabled(model.autoDeleteHours == 0)
                SettingsCaption(model.autoDeleteHours == 0
                    ? "Clips stay until you reach the item limit above."
                    : "Each clip is deleted this long after you last copied or pasted it.")
            } header: {
                Text("Auto-delete")
            }

            Section {
                Toggle("Clear history when ClipCap quits", isOn: $clearOnQuit)
                Toggle("Clear history when the screen locks", isOn: $clearOnLock)
                SettingsCaption("Pinned items are kept. Quitting includes restarting your Mac and updating ClipCap.")
            }

            Section {
                HStack {
                    Text("Delete now")
                    Spacer()
                    Button("Last Hour…") { model.confirmDeleteLastHour() }
                    Button("All Unpinned…") { model.confirmClearHistory() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// "Never / 1 hour / … / Custom…", with an hours field for the custom choice.
private struct AutoDeletePicker: View {
    @ObservedObject var model: SettingsModel
    @State private var isCustom = false
    @State private var customHours = ""

    private static let customTag = -1

    private var showsCustomField: Bool {
        isCustom || !AutoDeleteOption.presets.contains(model.autoDeleteHours)
    }

    /// The typed value, if it's a whole number in the allowed range.
    private var typedHours: Int? {
        guard let value = Int(customHours.trimmingCharacters(in: .whitespaces)),
              Preferences.autoDeleteHoursRange.contains(value)
        else { return nil }
        return value
    }

    var body: some View {
        Picker("Delete clips after", selection: Binding(
            get: { showsCustomField ? Self.customTag : model.autoDeleteHours },
            set: { select($0) }
        )) {
            ForEach(AutoDeleteOption.presets, id: \.self) { hours in
                Text(AutoDeleteOption.title(hours: hours)).tag(hours)
            }
            Divider()
            Text("Custom…").tag(Self.customTag)
        }
        .onAppear {
            if model.autoDeleteHours > 0 { customHours = String(model.autoDeleteHours) }
        }

        if showsCustomField {
            HStack {
                Text("Custom time")
                Spacer()
                TextField("Hours", text: $customHours)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70)
                    .onSubmit(applyCustom)
                Text("hours")
                Button("Set", action: applyCustom)
                    .disabled(typedHours == nil || typedHours == model.autoDeleteHours)
            }
            SettingsCaption(customStatus)
        }
    }

    private var customStatus: String {
        if typedHours == nil {
            return "Enter a whole number of hours from 1 to \(Preferences.autoDeleteHoursRange.upperBound) (one year)."
        }
        if model.autoDeleteHours == 0 { return "Auto-delete is off until you press Set." }
        return "Currently deleting clips after \(AutoDeleteOption.title(hours: model.autoDeleteHours))."
    }

    private func select(_ tag: Int) {
        if tag == Self.customTag {
            if customHours.isEmpty { customHours = "12" }
            isCustom = true
        } else if model.setAutoDelete(hours: tag, includesPinned: model.autoDeleteIncludesPinned) {
            isCustom = false
        }
    }

    private func applyCustom() {
        guard let hours = typedHours else { return }
        model.setAutoDelete(hours: hours, includesPinned: model.autoDeleteIncludesPinned)
    }
}

/// Small grey explanation text under a setting.
private struct SettingsCaption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Shortcut

private struct ShortcutSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Open ClipCap")
                    Spacer()
                    ShortcutRecorder(combo: model.combo) { model.setHotkey($0) }
                        .frame(width: 170, height: 28)
                    Button("Reset") { model.resetHotkey() }
                        .disabled(model.combo == .default)
                }
                if let error = model.hotkeyError {
                    Text(error).font(.caption).foregroundStyle(.red)
                } else {
                    Text("Click the field and press a new shortcut. The default is ⌃V (Control + V), which doesn't clash with ⌘V paste.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                AppListEditor(bundleIDs: $model.hotkeyExcludedApps, emptyText: "The shortcut works in every app.")
                HStack {
                    Text("""
                        In Terminal-style apps ⌃V can mean "insert next character literally". \
                        Turn ClipCap's shortcut off there if you rely on it.
                        """)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu("Quick Add") {
                        ForEach(Self.terminalApps) { app in
                            Button(app.name) { add(app.id) }
                        }
                    }
                    .fixedSize()
                }
            } header: {
                Text("Disable the shortcut in these apps")
            }
        }
        .formStyle(.grouped)
    }

    private struct KnownApp: Identifiable {
        let id: String
        let name: String
    }

    private static let terminalApps: [KnownApp] = [
        KnownApp(id: "com.apple.Terminal", name: "Terminal"),
        KnownApp(id: "com.googlecode.iterm2", name: "iTerm2"),
        KnownApp(id: "dev.warp.Warp-Stable", name: "Warp"),
        KnownApp(id: "com.mitchellh.ghostty", name: "Ghostty"),
        KnownApp(id: "org.gnu.Emacs", name: "Emacs"),
        KnownApp(id: "net.kovidgoyal.kitty", name: "kitty"),
        KnownApp(id: "org.alacritty", name: "Alacritty"),
    ]

    private func add(_ id: String) {
        if !model.hotkeyExcludedApps.contains(id) {
            model.hotkeyExcludedApps.append(id)
        }
    }
}

// MARK: - Privacy

private struct PrivacySettingsView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage(PrefKey.monitoringPaused) private var paused = false
    @AppStorage(PrefKey.ignorePasswordManagers) private var ignorePasswordManagers = true
    @AppStorage(PrefKey.skipSensitiveText) private var skipSensitiveText = true
    @AppStorage(PrefKey.saveText) private var saveText = true
    @AppStorage(PrefKey.saveImages) private var saveImages = true
    @AppStorage(PrefKey.saveFiles) private var saveFiles = true

    var body: some View {
        Form {
            Section {
                Toggle("Pause clipboard monitoring", isOn: $paused)
            }

            Section {
                Toggle("Text, links and code", isOn: $saveText)
                Toggle("Images", isOn: $saveImages)
                Toggle("Copied files (their location, not their contents)", isOn: $saveFiles)
                SettingsCaption("Changes apply to new copies. Clips already in your history stay until you delete them.")
            } header: {
                Text("Save to history")
            }

            Section {
                Toggle("Skip password managers", isOn: $ignorePasswordManagers)
                Toggle("Skip text that looks like a secret", isOn: $skipSensitiveText)
                SettingsCaption("""
                    Passwords, 6-digit login codes, card numbers and API keys. This is a best guess: it can miss a \
                    secret, or skip an ordinary 6-digit number. Anything an app marks as private is always skipped.
                    """)
                Toggle("Require Touch ID or password to open history", isOn: Binding(
                    get: { model.requireAuthentication },
                    set: { model.setRequireAuthentication($0) }
                ))
                if let error = model.authenticationError {
                    Text(error).font(.caption).foregroundStyle(.red)
                } else {
                    SettingsCaption("Asks again after 5 minutes, or when the screen locks.")
                }
            } header: {
                Text("Protection")
            }

            Section {
                AppListEditor(bundleIDs: $model.ignoredApps, emptyText: "No apps ignored.")
            } header: {
                Text("Never save copies from these apps")
            }

            Section {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Color.accentColor)
                        .font(.system(size: 18))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Your clipboard never leaves this Mac")
                            .font(.system(size: 13, weight: .medium))
                        SettingsCaption("""
                            No accounts, no cloud, no analytics. History is stored in your Library folder. \
                            It isn't encrypted, so turn on FileVault to protect it if your Mac is lost.
                            """)
                    }
                    Spacer()
                    Button("Show in Finder") { model.revealDataFolder() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - About

private struct AboutSettingsView: View {
    @ObservedObject var model: SettingsModel

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("ClipCap")
                .font(.system(size: 24, weight: .semibold))
            Text(version)
                .foregroundStyle(.secondary)
            Text("A fast, native, Windows-style clipboard history for macOS.\nFree and open source under the MIT License.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Link("GitHub", destination: Links.repository)
                Link("Report an Issue", destination: Links.issues)
                if model.updater.isAvailable {
                    Button("Check for Updates…") { model.updater.checkForUpdates() }
                }
            }
            .padding(.top, 4)
            Spacer()
            Text("Made by Rahul Kumar and contributors")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum Links {
    static let repository = URL(string: "https://github.com/Rahulupadhyay02/ClipCap")!
    static let issues = URL(string: "https://github.com/Rahulupadhyay02/ClipCap/issues")!
}

// MARK: - App list editor

struct AppListEditor: View {
    @Binding var bundleIDs: [String]
    var emptyText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if bundleIDs.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .center)
            } else {
                ForEach(bundleIDs, id: \.self) { id in
                    let info = AppInfo(bundleID: id)
                    HStack(spacing: 8) {
                        if let icon = info.icon {
                            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                        } else {
                            Image(systemName: "app.dashed").frame(width: 18, height: 18)
                        }
                        Text(info.name)
                        Spacer()
                        Button {
                            bundleIDs.removeAll { $0 == id }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    }
                }
            }
            HStack {
                Spacer()
                Button {
                    let picked = SettingsModel.pickApps()
                    for id in picked where !bundleIDs.contains(id) {
                        bundleIDs.append(id)
                    }
                } label: {
                    Label("Add App…", systemImage: "plus")
                }
            }
        }
    }
}
