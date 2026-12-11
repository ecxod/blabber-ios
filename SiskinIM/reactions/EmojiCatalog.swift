import Foundation

/// The complete Unicode catalog is bundled; opening/searching it never uses the network.
final class EmojiCatalog {
    struct Entry: Decodable {
        let emoji: String
        let name: String
        let germanName: String
        let keywords: String

        func title(locale: Locale = .current) -> String {
            locale.identifier.hasPrefix("de") ? germanName : name
        }
        func matches(_ query: String) -> Bool {
            let fold: (String) -> String = { $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de")) }
            let haystack = fold(emoji.replacingOccurrences(of: "\u{FE0F}", with: "") + " " + name + " " + germanName + " " + keywords)
            return fold(query.replacingOccurrences(of: "\u{FE0F}", with: "")).split(whereSeparator: { $0.isWhitespace }).allSatisfy { haystack.contains($0) }
        }
    }
    struct Group: Decodable {
        let name: String
        let emojis: [Entry]
    }
    private struct Document: Decodable {
        let version: String
        let groups: [Group]
        let aliases: [String]
    }
    let version: String
    let groups: [Group]
    private let sequences: Set<String>

    static let shared: EmojiCatalog? = {
        guard let url = Bundle.main.url(forResource: "EmojiCatalog", withExtension: "json") else { return nil }
        return try? EmojiCatalog(url: url)
    }()

    init(url: URL) throws {
        let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
        version = document.version
        groups = document.groups
        sequences = Set(document.aliases + document.groups.flatMap { $0.emojis.map { $0.emoji } })
    }

    func contains(_ value: String) -> Bool { sequences.contains(value) }

    /// Match a whole Unicode emoji sequence, including flags, keycaps and ZWJ
    /// families. Plain digits, prose, text-style symbols and two emojis stay small.
    func singleEmoji(in message: String) -> String? {
        let value = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, sequences.contains(value), !value.contains("\u{FE0E}") else { return nil }
        if ["©", "®", "™"].contains(value) { return nil }
        return value
    }
}
