import ClipCapCore
import SwiftUI

/// First-launch welcome, including the Accessibility permission walkthrough.
struct OnboardingView: View {
    var shortcut: String
    var onFinish: () -> Void

    @State private var granted = Accessibility.isTrusted

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 84, height: 84)
                Text("Welcome to ClipCap")
                    .font(.system(size: 24, weight: .semibold))
                Text("Your clipboard history, one shortcut away.")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 34)
            .padding(.bottom, 22)

            VStack(alignment: .leading, spacing: 16) {
                FeatureRow(
                    symbol: "keyboard",
                    title: "Press \(shortcut) anywhere",
                    detail: "The history panel opens right where you're typing. Use ↑ ↓ and ⏎, or ⌘1–9."
                )
                FeatureRow(
                    symbol: "square.stack.3d.up",
                    title: "Text, code, links and images",
                    detail: "Everything you copy is saved automatically. Pin the things you reuse."
                )
                FeatureRow(
                    symbol: "lock.shield",
                    title: "Private by design",
                    detail: "Your clips never leave your Mac. Copies from password managers and text that looks "
                        + "like a password are skipped. No filter is perfect, so you can also auto-delete old clips."
                )
            }
            .padding(.horizontal, 40)

            accessibilityCard
                .padding(.horizontal, 32)
                .padding(.top, 24)

            Spacer(minLength: 16)

            HStack {
                if !granted {
                    Button("Skip for Now", action: onFinish)
                        .buttonStyle(.borderless)
                }
                Spacer()
                Button(granted ? "Get Started" : "Done", action: onFinish)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
        }
        .frame(width: 500, height: 620)
        .task {
            // Watch for the permission being granted in System Settings.
            while !Task.isCancelled {
                let now = Accessibility.isTrusted
                if now != granted { granted = now }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private static let grantedText = "ClipCap can paste the item you pick straight into the app you're using."
    private static let explanationText = """
        To paste the item you pick straight into your app, ClipCap sends a ⌘V keystroke for you. \
        macOS asks you to allow this under Privacy & Security › Accessibility. \
        ClipCap never reads your screen or keystrokes.
        """

    private var accessibilityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: granted ? "checkmark.circle.fill" : "hand.point.up.left.fill")
                    .foregroundStyle(granted ? Color.green : Color.accentColor)
                    .font(.system(size: 18))
                Text(granted ? "Auto-paste is ready" : "Allow auto-paste")
                    .font(.system(size: 14, weight: .semibold))
            }
            Text(granted ? Self.grantedText : Self.explanationText)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !granted {
                HStack {
                    Button("Open Accessibility Settings") {
                        Accessibility.requestPermissionPrompt()
                        Accessibility.openSystemSettings()
                    }
                    .controlSize(.regular)
                    Spacer()
                }
                Text("Turn on ClipCap in the list. If an older ClipCap is already listed, remove it with − and turn the new one on.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(granted ? Color.green.opacity(0.5) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
