import Foundation
import Martin

/// XEP-0444 replaces the sender's entire set, including the empty set.
enum MessageReaction {
    static let namespace = "urn:xmpp:reactions:0"
    static let suggestions = ["👍", "❤️", "😂", "😮", "😢", "🙏"]
    struct Update: Equatable {
        let target: String
        let emojis: [String]
    }

    static func emoji(_ value: String) -> Bool {
        guard value.count == 1, value.utf8.count <= 64 else { return false }
        if EmojiCatalog.shared?.contains(value) == true { return true }
        // Exclude plain ASCII digits, # and *, while retaining keycaps, flags,
        // skin tones and ZWJ sequences as one extended grapheme cluster.
        return value.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0x20E3 || $0.value == 0xFE0F }
            || value.unicodeScalars.contains { $0.properties.isEmoji && $0.value > 0x7F }
    }

    static func read(_ message: Message) -> Update? {
        let elements = message.getChildren(name: "reactions", xmlns: namespace)
        guard elements.count == 1, let element = elements.first,
              let target = element.getAttribute("id"), !target.isEmpty, target.utf8.count <= 1024,
              element.children.count <= 32 else { return nil }
        var values: [String] = []
        for child in element.children {
            guard child.name == "reaction", child.xmlns == nil || child.xmlns == namespace,
                  child.children.isEmpty, let value = child.value, emoji(value) else { continue }
            if !values.contains(value) { values.append(value) }
        }
        // A malformed nonempty payload must not erase a valid previous set.
        guard element.children.isEmpty || !values.isEmpty else { return nil }
        return Update(target: target, emojis: values.sorted())
    }

    static func element(_ update: Update) -> Element {
        let element = Element(name: "reactions", attributes: ["id": update.target, "xmlns": namespace])
        element.addChildren(Array(Set(update.emojis)).sorted().map { Element(name: "reaction", cdata: $0) })
        return element
    }

    static func newer(timestamp: Double, id: String, than oldTimestamp: Double, id oldID: String) -> Bool {
        id != oldID && (timestamp > oldTimestamp || (timestamp == oldTimestamp && id > oldID))
    }

    /// Do not trust stanza-id elements issued by a third party.
    static func target(message: Message, room: BareJID?) -> String? {
        if let room = room { return message.stanzaId?[room] }
        return message.id
    }

    static func directSender(_ message: Message, account: BareJID, peer: BareJID) -> BareJID? {
        guard (message.type ?? .chat) == .chat, let from = message.from?.bareJid,
              let to = message.to?.bareJid,
              (from == account && to == peer) || (from == peer && to == account) else { return nil }
        return from
    }
}
