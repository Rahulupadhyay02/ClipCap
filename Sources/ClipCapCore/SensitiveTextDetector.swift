import Foundation

/// Spots text that looks like a secret, so it is never written to the history.
///
/// This is a best-effort filter on top of the pasteboard privacy markers. It
/// favours few false alarms: an ordinary word, identifier, file name, commit
/// hash or sentence must always be saved.
public enum SensitiveTextDetector {
    public enum Match: String, Equatable, Sendable {
        case apiKey
        case cardNumber
        case loginCode
        case password
    }

    /// Returns what the text looks like, or `nil` if it seems safe to save.
    public static func match(_ text: String) -> Match? {
        // Secrets are short. Only the start of huge clips is checked.
        let sample = String(text.prefix(100_000))
        if containsAPIKey(sample) { return .apiKey }

        let trimmed = sample.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64 else { return nil }
        if isCardNumber(trimmed) { return .cardNumber }
        if isLoginCode(trimmed) { return .loginCode }
        if looksLikePassword(trimmed) { return .password }
        return nil
    }

    // MARK: API keys

    private static let apiKeyRegex = regex([
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
        #"\bsk-[A-Za-z0-9_-]{20,}"#,                      // OpenAI, Anthropic
        #"\b[sr]k_live_[A-Za-z0-9]{16,}"#,                // Stripe
        #"\bgh[pousr]_[A-Za-z0-9]{36,}"#,                 // GitHub
        #"\bgithub_pat_[A-Za-z0-9_]{22,}"#,
        #"\bglpat-[A-Za-z0-9_-]{20,}"#,                   // GitLab
        #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#,                // AWS
        #"\bAIza[0-9A-Za-z_-]{35}"#,                      // Google
        #"\bxox[abprs]-[A-Za-z0-9-]{10,}"#,               // Slack
        #"\bnpm_[A-Za-z0-9]{36}"#,
        #"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#, // JWT
    ].joined(separator: "|"))

    static func containsAPIKey(_ text: String) -> Bool {
        matches(apiKeyRegex, text)
    }

    // MARK: Card numbers

    private static let cardShapeRegex = regex(#"^[2-6](?:[ -]?[0-9]){12,18}$"#)

    static func isCardNumber(_ text: String) -> Bool {
        guard matches(cardShapeRegex, text) else { return false }
        return passesLuhn(text.compactMap(\.wholeNumberValue))
    }

    /// The checksum every payment card number satisfies.
    static func passesLuhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (offset, digit) in digits.reversed().enumerated() {
            if offset.isMultiple(of: 2) {
                sum += digit
            } else {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            }
        }
        return sum.isMultiple(of: 10)
    }

    // MARK: Login codes

    /// "123456", "123 456", "123-456" or "G-123456".
    private static let loginCodeRegex = regex(#"^(?:G-)?[0-9]{3}[ -]?[0-9]{3}$"#)

    static func isLoginCode(_ text: String) -> Bool {
        matches(loginCodeRegex, text)
    }

    // MARK: Passwords

    private static let passwordSymbols = CharacterSet(charactersIn: "!@#$%^&*?~")
    /// Typical of code, paths and markup rather than passwords.
    private static let codeCharacters = CharacterSet(charactersIn: "(){}[]<>;,\"'`/\\=|:")

    /// Single words that mix cases, digits and symbols but aren't passwords.
    private static let harmlessRegex = regex([
        #"^[^@\s]+@[^@\s]+\.[A-Za-z]{2,}$"#,              // email address
        #"^[@#][A-Za-z0-9_.-]+$"#,                        // @handle, #hashtag, #hexcolour
        #"^[@A-Za-z0-9._-]+@[\^~]?[0-9]+\.[0-9].*$"#,     // package@1.2.3
    ].joined(separator: "|"))

    /// One 8–64 character word containing lower case, upper case, a digit and a symbol.
    static func looksLikePassword(_ text: String) -> Bool {
        guard (8...64).contains(text.count),
              text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              text.rangeOfCharacter(from: codeCharacters) == nil,
              text.rangeOfCharacter(from: passwordSymbols) != nil,
              text.contains(where: { $0.isASCII && $0.isLowercase }),
              text.contains(where: { $0.isASCII && $0.isUppercase }),
              text.contains(where: { $0.isASCII && $0.isNumber })
        else { return false }
        return !matches(harmlessRegex, text)
    }

    // MARK: Helpers

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern)
    }

    private static func matches(_ regex: NSRegularExpression?, _ text: String) -> Bool {
        guard let regex else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }
}

/// What the user allows ClipCap to save (Settings › Privacy).
public struct CaptureRules: Equatable, Sendable {
    public var saveText: Bool
    public var saveImages: Bool
    public var saveFiles: Bool
    public var skipSensitiveText: Bool

    public init(saveText: Bool = true, saveImages: Bool = true, saveFiles: Bool = true, skipSensitiveText: Bool = true) {
        self.saveText = saveText
        self.saveImages = saveImages
        self.saveFiles = saveFiles
        self.skipSensitiveText = skipSensitiveText
    }

    public static var current: CaptureRules {
        CaptureRules(
            saveText: Preferences.saveText,
            saveImages: Preferences.saveImages,
            saveFiles: Preferences.saveFiles,
            skipSensitiveText: Preferences.skipSensitiveText
        )
    }

    /// Whether the snapshot may be stored. Checks the payload in the same order
    /// as `ClipFactory`: files, then text, then images.
    public func allows(_ snapshot: PasteboardSnapshot) -> Bool {
        if !snapshot.fileURLs.isEmpty { return saveFiles }
        if let string = snapshot.string, !string.isEmpty {
            guard saveText else { return false }
            return !(skipSensitiveText && SensitiveTextDetector.match(string) != nil)
        }
        return saveImages
    }
}
