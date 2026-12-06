import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A click-to-record shortcut field.
struct ShortcutRecorder: NSViewRepresentable {
    var combo: KeyCombo
    var onRecord: (KeyCombo) -> Void

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton(combo: combo)
        button.onRecord = onRecord
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.onRecord = onRecord
        if !button.isRecording, button.combo != combo {
            button.combo = combo
        }
    }
}

final class RecorderButton: NSButton {
    var onRecord: ((KeyCombo) -> Void)?
    var combo: KeyCombo {
        didSet { updateTitle() }
    }
    private(set) var isRecording = false {
        didSet {
            updateTitle()
            // Release the global shortcut so pressing it here doesn't open the panel.
            HotKeyManager.shared.setSuspended(isRecording)
        }
    }

    init(combo: KeyCombo) {
        self.combo = combo
        super.init(frame: NSRect(x: 0, y: 0, width: 160, height: 28))
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(beginRecording)
        font = .systemFont(ofSize: 13, weight: .medium)
        updateTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 170, height: super.intrinsicContentSize.height)
    }

    private func updateTitle() {
        title = isRecording ? "Type shortcut…" : combo.displayString
    }

    @objc private func beginRecording() {
        isRecording = true
        window?.makeFirstResponder(self)
    }

    private func stopRecording() {
        if isRecording { isRecording = false }
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        handle(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else {
            return super.performKeyEquivalent(with: event)
        }
        handle(event)
        return true
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let keyCode = UInt32(event.keyCode)

        // Esc on its own cancels.
        if keyCode == UInt32(kVK_Escape), flags.isDisjoint(with: [.command, .control, .option, .shift]) {
            stopRecording()
            return
        }

        let carbon = KeyCombo.carbonFlags(from: flags)
        guard carbon != 0 || KeyCombo.isFunctionKey(keyCode) else {
            NSSound.beep()
            return
        }
        let newCombo = KeyCombo(keyCode: keyCode, carbonModifiers: carbon)
        combo = newCombo
        stopRecording()
        onRecord?(newCombo)
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stopRecording() }
        super.viewWillMove(toWindow: newWindow)
    }
}
