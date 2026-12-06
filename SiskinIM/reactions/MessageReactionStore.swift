import Foundation
import Martin
import TigaseSQLite3

/// An additive table keeps previous releases able to open the existing history.
/// Empty sets are tombstones: an older MAM result must not resurrect a removal.
final class MessageReactionStore {
    static let shared = MessageReactionStore()
    static let changed = Notification.Name("BlabberMessageReactionsChanged")
    struct Reactor: Codable {
        let identity: String
        let name: String
        let mine: Bool
        let emojis: [String]
        let timestamp: Double
        let event: String
    }
    struct Target {
        let id: String
        let aliases: [String]
    }
    private var ready = false
    private let lock = NSRecursiveLock()
    private let sessions = NSMapTable<MucOccupant, NSString>(keyOptions: .weakMemory, valueOptions: .strongMemory)

    private func prepare() throws {
        lock.lock(); defer { lock.unlock() }
        guard !ready else { return }
        try Database.main.writer { database in
            try database.execute("""
                CREATE TABLE IF NOT EXISTS message_reactions (
                  account TEXT NOT NULL, jid TEXT NOT NULL, target TEXT NOT NULL,
                  sender TEXT NOT NULL, data TEXT NOT NULL, stamp REAL NOT NULL, event TEXT NOT NULL,
                  previous TEXT, PRIMARY KEY(account, jid, target, sender));
                """)
            try database.execute("""
                CREATE TABLE IF NOT EXISTS message_reaction_ids (
                  history_id INTEGER NOT NULL REFERENCES chat_history(id) ON DELETE CASCADE,
                  wire_id TEXT NOT NULL, PRIMARY KEY(history_id, wire_id));
                """)
            try database.execute("""
                CREATE TRIGGER IF NOT EXISTS message_reactions_delete BEFORE DELETE ON chat_history BEGIN
                  DELETE FROM message_reactions WHERE account = old.account AND jid = old.jid
                    AND (target IN (old.stanza_id, old.remote_msg_id, old.correction_stanza_id)
                      OR target IN (SELECT wire_id FROM message_reaction_ids WHERE history_id = old.id));
                  DELETE FROM message_reaction_ids WHERE history_id = old.id;
                END;
                """)
        }
        ready = true
    }

    func target(for item: ConversationEntry) -> Target? {
        guard eligible(item) else { return nil }
        do {
            try prepare()
            return try Database.main.reader { database in
                let ids: [String] = try database.select("SELECT wire_id FROM message_reaction_ids WHERE history_id = ? ORDER BY rowid", params: [item.id]).mapAll { $0.string(at: 0) }
                return try database.select("SELECT stanza_id, remote_msg_id, correction_stanza_id FROM chat_history WHERE id = :id AND account = :account AND jid = :jid", params: ["id": item.id, "account": item.conversation.account, "jid": item.conversation.jid]).mapFirst { cursor -> Target? in
                    if item.conversation is Room {
                        guard let remote: String = cursor["remote_msg_id"] else { return nil }
                        return Target(id: remote, aliases: [remote])
                    }
                    guard let id = ids.first ?? cursor.string(for: "stanza_id") else { return nil }
                    let aliases = Array(Set(ids + [cursor.string(for: "stanza_id"), cursor.string(for: "correction_stanza_id")].compactMap { $0 }))
                    return Target(id: id, aliases: aliases)
                } ?? nil
            }
        } catch { return nil }
    }

    func eligible(_ item: ConversationEntry) -> Bool {
        guard !item.state.isError, !item.state.isUnsent, item.options.recipient == .none,
              item.conversation is Chat || item.conversation is Room else { return false }
        switch item.payload {
        case .message, .attachment, .location: return true
        default: return false
        }
    }

    /// Preserve the actual message/@id even when origin-id differs. Corrections
    /// keep their aliases attached to the original database row.
    func remember(message: Message, conversation: ConversationKey, sender: ConversationEntrySender) {
        guard message.type != .groupchat, let wireID = message.id, wireID.utf8.count <= 1024,
              let origin = message.lastMessageCorrectionId ?? message.originId ?? message.id,
              let id = DBChatHistoryStore.instance.findItemId(for: conversation, originId: origin, sender: sender) else { return }
        do {
            try prepare()
            try Database.main.writer { database in
                try database.update("INSERT OR IGNORE INTO message_reaction_ids(history_id, wire_id) VALUES (?, ?)", params: [id, wireID])
            }
        } catch { /* History remains usable when reaction storage is unavailable. */ }
    }

    func reactors(for item: ConversationEntry) -> [Reactor] {
        guard let target = target(for: item) else { return [] }
        return reactors(conversation: item.conversation, aliases: target.aliases)
    }

    private func reactors(conversation: ConversationKey, aliases: [String]) -> [Reactor] {
        do {
            try prepare()
            let records: [Reactor] = try Database.main.reader { database in
                try database.select("SELECT data FROM message_reactions WHERE account = ? AND jid = ? AND target IN (" + aliases.map { _ in "?" }.joined(separator: ",") + ")", params: [conversation.account, conversation.jid] + aliases.map { $0 as Any? }).mapAll { cursor -> Reactor? in
                    guard let data: String = cursor["data"] else { return nil }
                    return try? JSONDecoder().decode(Reactor.self, from: Data(data.utf8))
                }
            }
            var latest: [String: Reactor] = [:]
            for record in records {
                if let old = latest[record.identity], !MessageReaction.newer(timestamp: record.timestamp, id: record.event, than: old.timestamp, id: old.event) { continue }
                latest[record.identity] = record
            }
            return latest.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        } catch { return [] }
    }

    private func save(_ reactor: Reactor, target: String, conversation: ConversationKey) throws {
        try prepare()
        let data = String(decoding: try JSONEncoder().encode(reactor), as: UTF8.self)
        try Database.main.writer { database in
            let old: String? = try database.select("SELECT data FROM message_reactions WHERE account = ? AND jid = ? AND target = ? AND sender = ?", params: [conversation.account, conversation.jid, target, reactor.identity]).mapFirst { $0.string(at: 0) }
            if let old = old, let previous = try? JSONDecoder().decode(Reactor.self, from: Data(old.utf8)), !MessageReaction.newer(timestamp: reactor.timestamp, id: reactor.event, than: previous.timestamp, id: previous.event) { return }
            try database.update("INSERT OR REPLACE INTO message_reactions(account, jid, target, sender, data, stamp, event, previous) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", params: [conversation.account, conversation.jid, target, reactor.identity, data, reactor.timestamp, reactor.event, old])
        }
        notify(conversation)
    }

    private func notify(_ conversation: ConversationKey) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.changed, object: nil, userInfo: ["account": conversation.account.stringValue, "jid": conversation.jid.stringValue])
        }
    }

    private func occupantIdentity(room: Room, nickname: String, message: Message?, delayed: Bool) -> String? {
        if let id = message?.findChild(name: "occupant-id", xmlns: "urn:xmpp:occupant-id:0")?.getAttribute("id"), !id.isEmpty, id.utf8.count <= 1024 { return "occupant:" + id }
        if let jid = message?.findChild(name: "x", xmlns: "http://jabber.org/protocol/muc#user")?.findChild(name: "item")?.getAttribute("jid") { return "jid:" + JID(jid).bareJid.stringValue }
        // Current presence cannot authenticate the author of an old room history.
        guard !delayed, let occupant = room.occupant(nickname: nickname) else { return nil }
        if let id = occupant.presence.findChild(name: "occupant-id", xmlns: "urn:xmpp:occupant-id:0")?.getAttribute("id") { return "occupant:" + id }
        if let jid = occupant.jid?.bareJid { return "jid:" + jid.stringValue }
        lock.lock(); defer { lock.unlock() }
        if let id = sessions.object(forKey: occupant) { return id as String }
        let id = "session:" + UUID().uuidString
        sessions.setObject(id as NSString, forKey: occupant)
        return id
    }

    /// Called once on stream, carbons and archive paths, before body filtering.
    /// Returns true for reaction-only events, including invalid ones, so they
    /// cannot become ordinary messages, unread counts or notification bodies.
    func consume(message: Message, conversation: ConversationKey, timestamp: Date, archived: Bool) -> Bool {
        if message.type == .error {
            return reject(message: message, conversation: conversation)
        }
        guard message.findChild(name: "reactions", xmlns: MessageReaction.namespace) != nil,
              message.findChild(name: "encrypted", xmlns: "eu.siacs.conversations.axolotl") == nil,
              message.findChild(name: "openpgp", xmlns: "urn:xmpp:openpgp:0") == nil,
              message.findChild(name: "x", xmlns: "jabber:x:encrypted") == nil else { return false }
        guard let update = MessageReaction.read(message), let event = message.id ?? message.originId,
              event.utf8.count <= 1024 else { return true }
        let identity: String
        let name: String
        let mine: Bool
        if let room = conversation as? Room {
            guard message.type == .groupchat, message.from?.bareJid == room.jid,
                  let nickname = message.from?.resource, message.mix == nil,
                  let sender = occupantIdentity(room: room, nickname: nickname, message: message, delayed: archived || message.delay != nil) else { return true }
            identity = sender
            let own = occupantIdentity(room: room, nickname: room.nickname, message: nil, delayed: false)
            mine = sender == own
            name = mine ? NSLocalizedString("You", comment: "reaction author") : nickname
        } else {
            guard !(conversation is Channel), message.findChild(name: "x", xmlns: "http://jabber.org/protocol/muc#user") == nil, let sender = MessageReaction.directSender(message, account: conversation.account, peer: conversation.jid) else { return true }
            identity = "jid:" + sender.stringValue
            mine = sender == conversation.account
            name = mine ? NSLocalizedString("You", comment: "reaction author") : (conversation as? Conversation)?.displayName ?? sender.stringValue
        }
        do { try save(Reactor(identity: identity, name: name, mine: mine, emojis: update.emojis, timestamp: timestamp.timeIntervalSince1970, event: event), target: update.target, conversation: conversation) }
        catch { /* No effect on ordinary message delivery. */ }
        return true
    }

    private func reject(message: Message, conversation: ConversationKey) -> Bool {
        guard let event = message.id, message.from?.bareJid == conversation.jid, message.to?.bareJid == conversation.account else { return false }
        do {
            try prepare()
            let found: Bool = try Database.main.writer { database in
                let previous: [(String, String, String?)] = try database.select("SELECT target, sender, previous FROM message_reactions WHERE account = ? AND jid = ? AND event = ?", params: [conversation.account, conversation.jid, event]).mapAll { cursor in
                    guard let target: String = cursor["target"], let sender: String = cursor["sender"] else { return nil }
                    return (target, sender, cursor.string(for: "previous"))
                }
                for (target, sender, data) in previous {
                    if let data = data, let old = try? JSONDecoder().decode(Reactor.self, from: Data(data.utf8)) {
                        try database.update("UPDATE message_reactions SET data = ?, stamp = ?, event = ?, previous = NULL WHERE account = ? AND jid = ? AND target = ? AND sender = ? AND event = ?", params: [data, old.timestamp, old.event, conversation.account, conversation.jid, target, sender, event])
                    } else {
                        try database.delete("DELETE FROM message_reactions WHERE account = ? AND jid = ? AND target = ? AND sender = ? AND event = ?", params: [conversation.account, conversation.jid, target, sender, event])
                    }
                }
                return !previous.isEmpty
            }
            if found {
                notify(conversation)
                DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil, userInfo: ["account": conversation.account.stringValue, "jid": conversation.jid.stringValue, "error": message.errorText ?? NSLocalizedString("The server rejected this reaction.", comment: "reaction error")]) }
            }
            return found || message.findChild(name: "reactions", xmlns: MessageReaction.namespace) != nil
        } catch { return false }
    }

    func send(emojis: [String], for item: ConversationEntry, completion: @escaping (Result<Void, Error>) -> Void) {
        guard emojis.count <= 32, emojis.allSatisfy(MessageReaction.emoji),
              let target = target(for: item), let conversation = item.conversation as? Conversation,
              let client = conversation.context as? XMPPClient, client.isConnected else {
            completion(.failure(XMPPError.service_unavailable())); return
        }
        let identity: String
        if let room = conversation as? Room {
            guard room.state == .joined, let own = occupantIdentity(room: room, nickname: room.nickname, message: nil, delayed: false) else { completion(.failure(XMPPError.service_unavailable())); return }
            identity = own
        } else { identity = "jid:" + conversation.account.stringValue }
        let message = conversation.createMessage()
        message.body = nil
        message.isMarkable = false
        message.addChild(MessageReaction.element(.init(target: target.id, emojis: emojis)))
        message.addChild(Element(name: "store", xmlns: "urn:xmpp:hints"))
        let timestamp = Date()
        conversation.send(message: message) { result in
            do {
                try result.get()
                // Persist only after the writer accepted the send. Duplicate
                // room echoes/carbons are idempotent; server errors roll back.
                try self.save(Reactor(identity: identity, name: NSLocalizedString("You", comment: "reaction author"), mine: true, emojis: Array(Set(emojis)).sorted(), timestamp: timestamp.timeIntervalSince1970, event: message.id!), target: target.id, conversation: conversation)
                completion(Result<Void, Error>.success(Void()));
            } catch { completion(.failure(error)) }
        }
    }

    func removeHistory(account: BareJID, jid: BareJID?) {
        do {
            try prepare()
            try Database.main.writer { database in
                try database.delete("DELETE FROM message_reactions WHERE account = :account AND (:jid IS NULL OR jid = :jid)", params: ["account": account, "jid": jid])
            }
        } catch { }
    }
}
