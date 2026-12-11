import Foundation
import Martin
import TigaseSQLite3

enum MessageReactionChecks {
    static func run() throws {
        precondition(MessageReaction.suggestions.count == 6, "The quick reaction bar has six emoji and a separate plus button")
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
        let room = Room(context: client, jid: roomID, nickname: "Me", password: nil, dispatcher: QueueDispatcher(label: "reaction-muc"))
        try Database.main.writer { database in
            try database.update("INSERT INTO chat_history VALUES(3, ?, ?, 'occupant-origin', 'room-stable', NULL)", params: [account, roomID])
        }
        let roomItem = ConversationEntry(id: 3, conversation: room)
        precondition(store.target(for: roomItem)?.id == "room-stable")
        func roomEvent(_ id: String, nickname: String, occupant: String?, emojis: [String]) -> Message {
            let message = Message(); message.type = .groupchat; message.id = id
            message.from = roomID.with(resource: nickname); message.to = JID(account)
            message.addChild(MessageReaction.element(.init(target: "room-stable", emojis: emojis)))
            if let occupant = occupant { message.addChild(Element(name: "occupant-id", attributes: ["xmlns": "urn:xmpp:occupant-id:0", "id": occupant])) }
            return message
        }
        _ = store.consume(message: roomEvent("room-first", nickname: "Alice", occupant: "stable-alice", emojis: ["👍"]), conversation: room, timestamp: Date(timeIntervalSince1970: 100), archived: true)
        _ = store.consume(message: roomEvent("room-new-name", nickname: "Alice renamed", occupant: "stable-alice", emojis: ["❤️"]), conversation: room, timestamp: Date(timeIntervalSince1970: 200), archived: true)
        precondition(store.reactors(for: roomItem).count == 1 && store.reactors(for: roomItem).first?.emojis == ["❤️"], "A nickname change must update the same stable MUC sender")
        _ = store.consume(message: roomEvent("anonymous-old", nickname: "Alice renamed", occupant: nil, emojis: ["😂"]), conversation: room, timestamp: Date(timeIntervalSince1970: 300), archived: true)
        precondition(store.reactors(for: roomItem).count == 1, "A current nickname cannot authenticate an old anonymous reaction")
        let forgedRoom = roomEvent("forged-room", nickname: "Alice", occupant: "stable-alice", emojis: ["😂"])
        forgedRoom.from = JID("attacker@example.test")
        _ = store.consume(message: forgedRoom, conversation: room, timestamp: Date(timeIntervalSince1970: 400), archived: true)
        precondition(store.reactors(for: roomItem).first?.emojis == ["❤️"])
        try Database.main.writer { database in try database.delete("DELETE FROM chat_history WHERE id = 3") }
        let remaining: Int = try Database.main.reader { database in try database.select("SELECT count(*) FROM message_reactions WHERE jid = ?", params: [roomID]).mapFirst { $0.int(at: 0) } ?? -1 }
        precondition(remaining == 0, "Deleting the original message removes its reactions")
        store.removeHistory(account: account, jid: peer)
        precondition(store.reactors(for: item).isEmpty)
        print("XEP-0444 checks passed: emoji sequences, wire IDs, correction aliases, sender/conversation boundaries, replacement/removal, carbon replay, delayed history, encryption boundary and rejected-event rollback")
    }
}
