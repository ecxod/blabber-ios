import Foundation

@main
struct EmojiCatalogTests {
    static func main() throws {
        let catalog = try EmojiCatalog(url: URL(fileURLWithPath: CommandLine.arguments[1]))
        let entries = catalog.groups.flatMap { $0.emojis }
        precondition(entries.count == 3963 && catalog.groups.count == 9, "The full pinned Unicode catalog must ship")
        precondition(Set(entries.map { $0.emoji }).count == entries.count, "Duplicate picker choices")
        for entry in entries {
            precondition(catalog.singleEmoji(in: entry.emoji) == entry.emoji, "Lost emoji sequence: " + entry.name)
            precondition(entry.emoji.count == 1 && entry.emoji.utf8.count <= 64, "Choice must fit the reaction wire format")
        }
        for value in ["👍", "👍🏽", "❤️", "❤", "👨‍👩‍👧‍👦", "🇩🇪", "1️⃣", "🏴󠁧󠁢󠁳󠁣󠁴󠁿"] {
            precondition(catalog.singleEmoji(in: value) == value, "A complete sequence counts as one emoji")
        }
        precondition(catalog.singleEmoji(in: " \n👍🏽 \n") == "👍🏽")
        for value in ["", "hello", "1", "#", "*", "©", "®", "™", "😀 text", "😀😀", "😀\n😀", "❤\u{FE0E}", "😀\u{0301}", ":)"] {
            precondition(catalog.singleEmoji(in: value) == nil, "Ordinary or mixed text must stay small: " + value)
        }
        let heart = entries.first { $0.emoji == "❤️" }!
        precondition(heart.matches("Herz") && heart.matches("heart") && heart.matches("❤"))
        precondition(!heart.matches("Herz Katze"))
        precondition(heart.title(locale: Locale(identifier: "de_DE")) == "rotes Herz")
        let thumbs = entries.filter { $0.matches("Daumen hoch") }
        precondition(thumbs.contains { $0.emoji == "👍🏽" }, "Search must expose skin tone variants")
        precondition(entries.filter { $0.matches("👍🏽") }.map { $0.emoji } == ["👍🏽"])
        precondition(entries.contains { $0.emoji == "🇷🇴" && $0.matches("Rumänien") && $0.matches("rumanien") }, "German flag search must ignore accents")
        print("Complete offline emoji catalog: all sequences, skin tones, German/English search and single-emoji boundaries passed")
    }
}
