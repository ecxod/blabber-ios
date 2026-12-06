import Foundation
import Martin
import TigaseSQLite3

enum MessageReactionChecks {
    static func run() throws {
        for value in ["👍", "👍🏽", "❤️", "👨‍👩‍👧‍👦", "🇩🇪", "1️⃣"] { precondition(MessageReaction.emoji(value), value) }
        for value in ["", "hello", "1", "#", "👍❤️", "<script>"] { precondition(!MessageReaction.emoji(value), value) }
        let account = BareJID("me@example.test"), peer = BareJID("friend@example.test")
        let client = XMPPClient(); client.connectionConfiguration.userJid = account
        let chat = Chat(context: client, jid: peer)
        let otherChat = Chat(context: client, jid: BareJID("other@example.test"))
        let store = MessageReactionStore.shared
        try Database.main.writer { database in
            try database.execute("CREATE TABLE chat_history(id INTEGER PRIMARY KEY, account TEXT, jid TEXT, stanza_id TEXT, remote_msg_id TEXT, correction_stanza_id TEXT)")
            try database.update("INSERT INTO chat_history VALUES(1, ?, ?, 'origin', NULL, 'correction')", params: [account, peer])
            try database.update("INSERT INTO chat_history VALUES(2, ?, ?, 'origin', NULL, NULL)", params: [account, otherChat.jid])
        }
        let item = ConversationEntry(id: 1, conversation: chat)
        func event(_ id: String, _ emojis: [String], from: BareJID? = nil, target: String = "wire-original") -> Message {
            let message = Message(); message.type = .chat; message.id = id
            message.from = (from ?? peer).with(resource: "device"); message.to = JID(account)
            message.addChild(MessageReaction.element(.init(target: target, emojis: emojis)))
            return message
        }
        let original = Message(); original.type = .chat; original.id = "wire-original"; original.originId = "origin"
        store.remember(message: original, conversation: chat, sender: .buddy)
        precondition(store.target(for: item)?.id == "wire-original", "Direct reactions use message/@id rather than origin-id")
        let first = event("first", ["👍", "👍", "❤️"])
        precondition(MessageReaction.read(first)?.emojis == ["❤️", "👍"].sorted())
        precondition(store.consume(message: first, conversation: chat, timestamp: Date(timeIntervalSince1970: 100), archived: false))
        precondition(store.reactors(for: item).first?.emojis.count == 2)
        precondition(store.consume(message: first, conversation: chat, timestamp: Date(timeIntervalSince1970: 101), archived: true))
        precondition(store.reactors(for: item).count == 1, "Carbon/MAM replay is idempotent")
        _ = store.consume(message: event("remove", []), conversation: chat, timestamp: Date(timeIntervalSince1970: 200), archived: false)
        _ = store.consume(message: event("old", ["😂"]), conversation: chat, timestamp: Date(timeIntervalSince1970: 150), archived: true)
        precondition(store.reactors(for: item).first?.emojis.isEmpty == true, "Delayed history cannot resurrect a removed reaction")
        _ = store.consume(message: event("forged", ["😂"], from: BareJID("third@example.test")), conversation: chat, timestamp: Date(timeIntervalSince1970: 300), archived: false)
        precondition(store.reactors(for: item).first?.emojis.isEmpty == true, "Reject third-party direct reactions")
        precondition(store.reactors(for: ConversationEntry(id: 2, conversation: otherChat)).isEmpty, "Do not leak reactions into another conversation with the same ID")
        _ = store.consume(message: event("correction", ["🎉"], target: "correction"), conversation: chat, timestamp: Date(timeIntervalSince1970: 310), archived: false)
        precondition(store.reactors(for: item).first?.emojis == ["🎉"], "A correction ID maps to the original message")
        let encrypted = event("injected", ["😢"])
        encrypted.addChild(Element(name: "encrypted", xmlns: "eu.siacs.conversations.axolotl"))
        precondition(!store.consume(message: encrypted, conversation: chat, timestamp: Date(), archived: false), "An unsigned reaction extension must not swallow an OMEMO message")
        let rejection = Message(); rejection.type = .error; rejection.id = "correction"; rejection.from = JID(peer); rejection.to = JID(account)
        precondition(store.consume(message: rejection, conversation: chat, timestamp: Date(), archived: false))
        precondition(store.reactors(for: item).first?.emojis.isEmpty == true, "A rejection restores the previous sender set")
        let malformed = event("malformed", ["👍"]); malformed.addChild(MessageReaction.element(.init(target: "wire-original", emojis: [])))
        precondition(MessageReaction.read(malformed) == nil, "Reject multiple reaction elements")
        let roomID = BareJID("room@conference.example.test")
        let group = Message(); group.type = .groupchat; group.id = "untrusted-message-id"
        group.addChild(Element(name: "stanza-id", attributes: ["xmlns": "urn:xmpp:sid:0", "by": "forged.example.test", "id": "forged"]))
        precondition(MessageReaction.target(message: group, room: roomID) == nil)
        group.addChild(Element(name: "stanza-id", attributes: ["xmlns": "urn:xmpp:sid:0", "by": roomID.stringValue, "id": "room-stable"]))
        precondition(MessageReaction.target(message: group, room: roomID) == "room-stable", "Only the room's own stanza ID identifies a MUC message")
        store.removeHistory(account: account, jid: peer)
        precondition(store.reactors(for: item).isEmpty)
        print("XEP-0444 checks passed: emoji sequences, wire IDs, correction aliases, sender/conversation boundaries, replacement/removal, carbon replay, delayed history, encryption boundary and rejected-event rollback")
    }
}
