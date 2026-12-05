import Foundation

enum MessageSearchQuery {
    /// Treat input as words, never as FTS operators, column names or wildcards.
    static func expression(_ input: String) -> String? {
        let allowed = CharacterSet.alphanumerics.union(.nonBaseCharacters)
        let words = input.prefix(512).unicodeScalars.split { !allowed.contains($0) }
            .filter { $0.contains(where: { CharacterSet.alphanumerics.contains($0) }) }.prefix(20)
        guard !words.isEmpty else { return nil }
        return words.map { "\"" + String(String.UnicodeScalarView($0)) + "\"*" }.joined(separator: " AND ")
    }
}
