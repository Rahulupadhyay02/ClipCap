import AppKit
import ClipCapCore
import SwiftUI

/// A tiny, language-agnostic highlighter for code-card previews.
///
/// It colours comments, strings, numbers, keywords, types and function calls
/// with a single regular-expression pass over the first few lines only, and
/// caches the result per clip, so it costs nothing while scrolling.
@MainActor
enum SyntaxHighlighter {
    private static var cache: [String: AttributedString] = [:]
    private static let maxLines = 8

    private static let keywords: Set<String> = [
        // C-family / JS / TS / Swift / Kotlin / Java / Go / Rust
        "func", "function", "let", "var", "const", "return", "if", "else", "for", "while",
        "switch", "case", "break", "continue", "default", "class", "struct", "enum",
        "protocol", "interface", "extension", "import", "export", "from", "public",
        "private", "protected", "internal", "static", "final", "override", "async",
        "await", "try", "catch", "throw", "throws", "new", "this", "self", "super",
        "true", "false", "nil", "null", "undefined", "void", "in", "of", "typeof",
        "guard", "defer", "do", "repeat", "where", "as", "is", "init", "deinit",
        "package", "fn", "impl", "pub", "mut", "use", "mod", "match", "type", "val",
        "fun", "object", "when", "go", "chan", "select", "yield", "lambda",
        // Python / Ruby / shell
        "def", "elif", "pass", "with", "not", "and", "or", "None", "True", "False",
        "end", "then", "fi", "esac", "echo", "export",
        // SQL
        "SELECT", "FROM", "WHERE", "INSERT", "INTO", "VALUES", "UPDATE", "SET",
        "DELETE", "CREATE", "TABLE", "JOIN", "ON", "GROUP", "BY", "ORDER", "LIMIT",
    ]

    // Groups: 1 comment, 2 string, 3 number, 4 identifier.
    private static let regex: NSRegularExpression? = try? NSRegularExpression(
        // swiftlint:disable:next line_length
        pattern: #"(//[^\n]*|/\*[\s\S]*?\*/|(?<!\S)#\s[^\n]*)|("(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|`[^`]*`)|(\b\d+(?:\.\d+)?\b)|([A-Za-z_$][A-Za-z0-9_$]*)"#
    )

    static func highlight(_ item: ClipItem) -> AttributedString {
        let key = item.contentHash
        if let cached = cache[key] { return cached }

        let source = (item.text ?? "")
            .components(separatedBy: .newlines)
            .prefix(maxLines)
            .joined(separator: "\n")
        let result = highlight(source)

        if cache.count > 400 { cache.removeAll(keepingCapacity: true) }
        cache[key] = result
        return result
    }

    static func highlight(_ code: String) -> AttributedString {
        guard let regex else { return AttributedString(code) }
        let ns = code as NSString
        var output = AttributedString()
        var cursor = 0

        func append(_ range: NSRange, color: Color?) {
            guard range.length > 0 else { return }
            var piece = AttributedString(ns.substring(with: range))
            if let color { piece.foregroundColor = color }
            output.append(piece)
        }

        let matches = regex.matches(in: code, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let whole = match.range
            if whole.location > cursor {
                append(NSRange(location: cursor, length: whole.location - cursor), color: nil)
            }

            var color: Color?
            if match.range(at: 1).location != NSNotFound {
                color = Palette.comment
            } else if match.range(at: 2).location != NSNotFound {
                color = Palette.string
            } else if match.range(at: 3).location != NSNotFound {
                color = Palette.number
            } else if match.range(at: 4).location != NSNotFound {
                let word = ns.substring(with: whole)
                let next = nextNonSpaceCharacter(in: ns, after: whole.location + whole.length)
                if keywords.contains(word) {
                    color = Palette.keyword
                } else if next == "(" {
                    color = Palette.function
                } else if let first = word.unicodeScalars.first,
                          CharacterSet.uppercaseLetters.contains(first), word.count > 1 {
                    color = Palette.type
                }
            }
            append(whole, color: color)
            cursor = whole.location + whole.length
        }
        if cursor < ns.length {
            append(NSRange(location: cursor, length: ns.length - cursor), color: nil)
        }
        return output
    }

    private static func nextNonSpaceCharacter(in string: NSString, after index: Int) -> Character? {
        var i = index
        while i < string.length {
            let unit = string.character(at: i)
            if unit != 32 && unit != 9 {
                return Character(UnicodeScalar(unit) ?? " ")
            }
            i += 1
        }
        return nil
    }

    /// System colours adapt automatically to light and dark mode.
    private enum Palette {
        static let keyword = Color(nsColor: .systemPink)
        static let string = Color(nsColor: .systemGreen)
        static let number = Color(nsColor: .systemOrange)
        static let comment = Color(nsColor: .secondaryLabelColor)
        static let function = Color(nsColor: .systemBlue)
        static let type = Color(nsColor: .systemTeal)
    }
}
