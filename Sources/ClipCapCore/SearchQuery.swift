import Foundation

/// A search split into words. Text matches when it contains every word,
/// ignoring case and accents.
public struct SearchQuery: Equatable, Sendable {
    public let terms: [String]

    public init(_ text: String) {
        terms = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    public var isEmpty: Bool { terms.isEmpty }

    public func matches(_ haystack: String) -> Bool {
        terms.allSatisfy {
            haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}
