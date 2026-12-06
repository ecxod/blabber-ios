import Foundation
import CryptoKit
import Martin
import TigaseSQLite3

/// Keep the original ciphertext even when a key is temporarily absent. This is
/// independent of MAM retention and allows a later key import to repair history.
final class OpenPGPArchiveStore {
    static let shared = OpenPGPArchiveStore();
    struct Record: Codable {
        var account: String;
        var conversation: String;
        var sender: String;
        var from: String;
        var to: String;
        var group: Bool;
        var id: String;
        var correction: String?;
        var timestamp: Date;
        var ciphertext: Data;
        var legacy: Bool? = nil;
    }
    let queue = DispatchQueue(label: "de.xmpp.blabber.openpgp.archive", qos: .utility);
    private let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OpenPGP/archive");
    private let lock = NSRecursiveLock();
    private let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }();
    private let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }();

    func record(message: Message, ciphertext: Data, account: BareJID, sender: BareJID, timestamp: Date) throws {
        guard let to = message.to, ciphertext.count <= 4 * 1024 * 1024 else { throw OpenPGPCrypto.Failure("Invalid encrypted archive record") };
        let from = message.from ?? JID(sender);
        let outgoing = message.from == nil || message.from?.bareJid == account;
        let conversation = message.type == .groupchat ? (outgoing ? to.bareJid : from.bareJid) : (from.bareJid == account ? to.bareJid : from.bareJid);
        let item = Record(account: account.stringValue, conversation: conversation.stringValue, sender: sender.stringValue,
            from: from.stringValue, to: to.stringValue, group: message.type == .groupchat,
            id: message.originId ?? message.id ?? UUID().uuidString, correction: message.lastMessageCorrectionId, timestamp: timestamp, ciphertext: ciphertext, legacy: message.findChild(name: "x", xmlns: "jabber:x:encrypted") != nil);
        try put(item);
    }
    func put(_ item: Record) throws {
        lock.lock(); defer { lock.unlock() };
        let identity = Data((item.account + "\u{0}" + item.conversation + "\u{0}" + item.id).utf8) + item.ciphertext;
        let name = SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined();
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true);
        let url = folder.appendingPathComponent(name + ".json");
        // A server echo must not replace the original timestamp of an own send.
        if !FileManager.default.fileExists(atPath: url.path) {
            try encoder.encode(item).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]);
        };
    }
    func records(account: String) throws -> [Record] {
        lock.lock(); defer { lock.unlock() };
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] };
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.map { try decoder.decode(Record.self, from: Data(contentsOf: $0)) }
            .filter { $0.account == account }.sorted { $0.timestamp < $1.timestamp };
    }
    func open(_ item: Record) throws -> OpenPGPCrypto.Response {
        let keys = OpenPGPKeyStore.shared.keys(account: item.account, jid: item.sender).filter { $0.trusted };
        let recipient = item.group ? item.conversation : JID(item.to).bareJid.stringValue;
        if item.legacy == true {
            var result = try OpenPGPCrypto.execute(.init(operation: "decryptLegacy", sender: item.sender, recipient: recipient,
                secretKeys: OpenPGPKeyStore.shared.secrets(account: item.account), publicKeys: keys.map { .init(jid: item.sender, data: $0.data) },
                data: item.ciphertext, verificationTime: Int64(item.timestamp.timeIntervalSince1970)))
            result.url = result.body.flatMap(OpenPGPLegacyPayload.attachment)
            return result
        }
        return try OpenPGPCrypto.execute(.init(operation: "decrypt", sender: item.sender, recipient: recipient,
            secretKeys: OpenPGPKeyStore.shared.secrets(account: item.account), publicKeys: keys.map { .init(jid: item.sender, data: $0.data) },
            data: item.ciphertext, correction: item.correction, verificationTime: Int64(item.timestamp.timeIntervalSince1970)));
    }
    func remove(account: String, conversation: String?, ids: Set<String>? = nil) {
        lock.lock(); defer { lock.unlock() };
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return };
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file), let record = try? decoder.decode(Record.self, from: data),
                  record.account == account, conversation == nil || record.conversation == conversation else { continue };
            if let ids = ids, !ids.contains(record.id) && !(record.correction.map { ids.contains($0) } ?? false) { continue };
            try? FileManager.default.removeItem(at: file);
        };
    }
    // Match only the original OX failure, including its author/direction and
    // timestamp. An unsigned reused stanza ID cannot overwrite other history.
    static let pendingSelection = """
    account=:account AND jid=:jid AND stanza_id=:id
    AND encryption=2 AND fingerprint='-373'
    AND state % 2 = :direction
    AND timestamp >= :before AND timestamp < :after
    AND ((:group=0 AND author_nickname IS NULL)
         OR (:group=1 AND (author_jid=:sender OR (author_jid IS NULL AND author_nickname=:nickname))))
    """;
    func retry(account: String) {
        queue.async {
            guard let records = try? self.records(account: account) else { return };
            for record in records {
                guard let decoded = try? self.open(record), let body = decoded.body else { continue };
                let key = ConversationKeyItem(account: BareJID(record.account), jid: BareJID(record.conversation));
                let parameters: [String: Any?] = ["account": record.account, "jid": record.conversation, "id": record.id,
                    "direction": record.sender == record.account ? 1 : 0,
                    "before": record.timestamp, "after": record.timestamp.addingTimeInterval(1),
                    "group": record.group ? 1 : 0, "sender": record.sender, "nickname": JID(record.from).resource];
                let pendingQuery = record.legacy == true ? Self.pendingSelection.replacingOccurrences(of: "fingerprint='-373'", with: "fingerprint='-27'") : Self.pendingSelection
                let rows = (try? Database.main.reader { db in
                    try db.select("SELECT id FROM chat_history WHERE " + pendingQuery, params: parameters).mapAll { $0.int(for: "id") }
                }) ?? [];
                for row in rows {
                    do {
                        var values = parameters;
                        values["row"] = row; values["body"] = decoded.url ?? body;
                        values["newFingerprint"] = record.legacy == true ? "pgp27:" + (decoded.signed == true ? (decoded.fingerprint ?? "") : "unsigned") : "ox:" + (decoded.fingerprint ?? "");
                        values["encryptionKind"] = record.legacy == true ? MessageEncryption.openpgpLegacy.rawValue : MessageEncryption.openpgp.rawValue;
                        values["itemType"] = decoded.url == nil ? ItemType.message.rawValue : ItemType.attachment.rawValue;
                        values["oob"] = decoded.url;
                        try Database.main.writer { db in
                            try db.update("UPDATE chat_history SET data=:body,encryption=:encryptionKind,fingerprint=:newFingerprint,item_type=:itemType,appendix=CASE WHEN :oob IS NOT NULL THEN COALESCE(appendix,'{}') ELSE appendix END WHERE id=:row AND " + pendingQuery, params: values);
                        };
                        if let entry = DBChatHistoryStore.instance.message(for: key, withId: row) {
                            DBChatHistoryStore.instance.events.send(.updated(entry));
                            DispatchQueue.main.async { NotificationCenter.default.post(name: DBChatHistoryStore.MESSAGE_UPDATED, object: entry) };
                        };
                    } catch { continue };
                };
            };
        };
    }
}
