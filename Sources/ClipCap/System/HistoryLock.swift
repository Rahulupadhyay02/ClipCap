import ClipCapCore
import Foundation
import LocalAuthentication

/// Asks for Touch ID (or the Mac password) before the history is shown.
///
/// This keeps someone at an unlocked Mac out of the panel. It does not encrypt
/// the files on disk.
@MainActor
final class HistoryLock {
    static let shared = HistoryLock()

    /// After unlocking, the panel opens freely for this long.
    private static let gracePeriod: TimeInterval = 5 * 60

    private var unlockedAt: TimeInterval?
    private(set) var isPrompting = false

    private init() {}

    /// Whether the panel may open without asking.
    var isOpen: Bool {
        guard Preferences.requireAuthentication else { return true }
        guard let unlockedAt else { return false }
        return ProcessInfo.processInfo.systemUptime - unlockedAt < Self.gracePeriod
    }

    /// Forgets the last unlock, so the next opening asks again.
    func lock() {
        unlockedAt = nil
    }

    /// Shows the system prompt. `completion` gets an error message on failure,
    /// or `nil` message when the user simply cancelled.
    func authenticate(reason: String, completion: @escaping @MainActor (_ success: Bool, _ message: String?) -> Void) {
        guard !isPrompting else { return }
        isPrompting = true

        let context = LAContext()
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, error in
            let code = (error as? LAError)?.code
            let cancelled = code == .userCancel || code == .systemCancel || code == .appCancel
            let message = success || cancelled ? nil : error?.localizedDescription
            Task { @MainActor in
                let lock = HistoryLock.shared
                lock.isPrompting = false
                if success { lock.unlockedAt = ProcessInfo.processInfo.systemUptime }
                completion(success, message)
            }
        }
    }
}
