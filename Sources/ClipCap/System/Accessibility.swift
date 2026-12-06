import AppKit
import ApplicationServices

/// Accessibility permission helpers, plus text-caret lookup for positioning.
enum Accessibility {
    /// Whether ClipCap may post synthetic keystrokes (needed for auto-paste).
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt and adds ClipCap to the Accessibility list.
    static func requestPermissionPrompt() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Opens System Settings › Privacy & Security › Accessibility.
    static func openSystemSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    /// The on-screen rectangle of the text caret in the focused app, in Cocoa
    /// (bottom-left origin) screen coordinates. Returns `nil` when unknown —
    /// many apps (Electron, some browsers) don't expose it.
    static func caretRect() -> CGRect? {
        guard isTrusted else { return nil }

        let systemWide = AXUIElementCreateSystemWide()
        // Never let a hung app slow down the panel.
        AXUIElementSetMessagingTimeout(systemWide, 0.05)

        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef
        ) == .success, let focusedRef, CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else {
            return nil
        }
        // The CFGetTypeID check above guarantees this cast succeeds.
        let element = focusedRef as! AXUIElement // swiftlint:disable:this force_cast
        AXUIElementSetMessagingTimeout(element, 0.05)

        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXSelectedTextRangeAttribute as CFString, &rangeRef
        ) == .success, let rangeRef else {
            return nil
        }

        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, kAXBoundsForRangeParameterizedAttribute as CFString, rangeRef, &boundsRef
        ) == .success, let boundsRef, CFGetTypeID(boundsRef) == AXValueGetTypeID() else {
            return nil
        }

        var rect = CGRect.zero
        // The CFGetTypeID check above guarantees this cast succeeds.
        let boundsValue = boundsRef as! AXValue // swiftlint:disable:this force_cast
        guard AXValueGetValue(boundsValue, .cgRect, &rect) else { return nil }
        guard rect.origin != .zero || rect.size != .zero else { return nil }

        // AX uses top-left origin relative to the primary screen.
        guard let primary = NSScreen.screens.first else { return nil }
        let flippedY = primary.frame.maxY - rect.maxY
        let cocoaRect = CGRect(x: rect.minX, y: flippedY, width: max(rect.width, 1), height: max(rect.height, 1))

        // Reject nonsense values some apps report.
        guard NSScreen.screens.contains(where: { $0.frame.intersects(cocoaRect.insetBy(dx: -2, dy: -2)) }) else {
            return nil
        }
        return cocoaRect
    }
}
