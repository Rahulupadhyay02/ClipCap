import Foundation

/// Classifies copied text as a URL, a code snippet, rich text or plain text.
public enum ContentClassifier {

    public static func classify(text: String, hasRichText: Bool) -> ClipKind {
        if isURL(text) { return .url }
        if looksLikeCode(text) { return .code }
        return hasRichText ? .richText : .text
    }

    /// A single http(s)/ftp/mailto link with no surrounding whitespace.
    public static func isURL(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 4096,
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased()
        else { return false }

        switch scheme {
        case "http", "https", "ftp":
            return (url.host?.isEmpty == false)
        case "mailto":
            return trimmed.contains("@")
        default:
            return false
        }
    }

    private static let codeLinePrefixes: [String] = [
        "func ", "function ", "def ", "class ", "struct ", "enum ", "interface ",
        "import ", "from ", "#include", "#import", "package ", "using ",
        "const ", "let ", "var ", "public ", "private ", "protected ", "static ",
        "return ", "if (", "if let ", "for (", "for ", "while (", "switch ",
        "case ", "else", "try ", "catch", "async ", "await ", "export ",
        "SELECT ", "INSERT ", "UPDATE ", "DELETE ", "CREATE ", "<div", "<!DOCTYPE",
        "#!/", "@", "fn ", "impl ", "pub ", "val ", "fun ",
    ]

    private static let shellPrefixes: [String] = [
        "git ", "npm ", "npx ", "yarn ", "pnpm ", "brew ", "sudo ", "cd ", "ls ",
        "mkdir ", "rm ", "cp ", "mv ", "curl ", "wget ", "docker ", "kubectl ",
        "swift ", "xcodebuild ", "pip ", "python ", "python3 ", "node ", "cargo ",
        "go ", "ssh ", "chmod ", "export ", "echo ",
    ]

    /// A light-weight heuristic: scores structural signals typical of source code.
    public static func looksLikeCode(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4, trimmed.count <= 200_000 else { return false }

        let lines = trimmed
            .split(separator: "\n", omittingEmptySubsequences: true)
            .prefix(200)
            .map { String($0) }

        // Single-line snippets: only obvious shell commands or statements.
        if lines.count == 1 {
            let line = lines[0]
            if shellPrefixes.contains(where: { line.hasPrefix($0) }) { return true }
            if line.hasSuffix(";") && line.contains("(") && line.contains(")") { return true }
            if line.contains("=>") && line.contains("(") { return true }
            return false
        }

        var score = 0
        var structuredLines = 0
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if codeLinePrefixes.contains(where: { line.hasPrefix($0) }) { score += 2 }
            let indented = raw.hasPrefix("    ") || raw.hasPrefix("\t")
            if line.hasSuffix("{") || line.hasSuffix("}") || line.hasSuffix(";")
                || line.hasSuffix(")") || (line.hasSuffix(":") && indented) {
                structuredLines += 1
            }
            if line.hasPrefix("//") || line.hasPrefix("/*") { score += 1 }
            if indented { score += 1 }
            if line.contains("->") || line.contains("=>") || line.contains("==") || line.contains("!=")
                || line.contains("&&") || line.contains("||") { score += 1 }
        }

        let symbolSet = CharacterSet(charactersIn: "{}()[];=<>")
        let symbolCount = trimmed.unicodeScalars.filter { symbolSet.contains($0) }.count
        let symbolRatio = Double(symbolCount) / Double(max(1, trimmed.count))

        let lineCount = max(1, lines.count)
        score += structuredLines * 2
        if symbolRatio > 0.04 { score += 2 }
        if symbolRatio > 0.08 { score += 2 }

        // Prose has long lines full of spaces; code tends to be denser.
        let proseLike = lines.filter { $0.count > 100 && $0.split(separator: " ").count > 15 }.count
        score -= proseLike * 3

        return score >= max(4, Int((Double(lineCount) * 0.6).rounded(.up)))
    }
}
