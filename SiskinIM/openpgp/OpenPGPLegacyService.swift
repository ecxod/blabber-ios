import Foundation
import Martin

/// XEP-0027 compatibility. Never used as an automatic fallback for OX.
final class OpenPGPLegacyService {
    static let shared = OpenPGPLegacyService()
    static let namespace = "jabber:x:encrypted"
    private let queue = DispatchQueue(label: "de.xmpp.blabber.pgp27", qos: .userInitiated)
    private let store = OpenPGPKeyStore.shared

    func prepare(client: XMPPClient, jid: BareJID, completion: @escaping () -> Void = {}) {
        OpenPGPService.shared.fetch(client: client, jid: jid) { _ in
            if (try? self.store.legacyRecipients(account: client.userBareJid.stringValue, jid: jid.stringValue)) != nil { completion(); return }
            OpenPGPKeyserverSearch.shared.search(account: client.userBareJid.stringValue, jid: jid.stringValue, completion: completion)
        }
    }
    func ensurePublicKey(client: XMPPClient, jid: BareJID, completion: @escaping (Result<Void, Error>) -> Void) {
        prepare(client: client, jid: jid) {
            do { _ = try self.store.legacyRecipients(account: client.userBareJid.stringValue, jid: jid.stringValue); completion(.success(Void())) }
            catch { completion(.failure(error)) }
        }
    }
    func encrypt(message: Message, client: XMPPClient, recipients: [BareJID], completion: @escaping (Result<Message, Error>) -> Void) {
        let account = client.userBareJid
        let lock = NSLock()
        var finished = false
        func finish(_ result: Result<Message, Error>) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true; lock.unlock()
            completion(result)
        }
        func active() -> Bool { lock.lock(); defer { lock.unlock() }; return !finished }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 45) {
            finish(.failure(OpenPGPCrypto.Failure("OpenPGP key discovery timed out. Please try again.")))
        }
        func collect(_ index: Int) {
            guard active() else { return }
            guard index < recipients.count else { seal(); return }
            let jid = recipients[index]
            if (try? self.store.legacyRecipients(account: account.stringValue, jid: jid.stringValue)) != nil { collect(index + 1); return }
            self.prepare(client: client, jid: jid) {
                do { _ = try self.store.legacyRecipients(account: account.stringValue, jid: jid.stringValue); collect(index + 1) }
                catch {
                    if error is OpenPGPKeyStore.PublishedKeyConflict { finish(.failure(error)); return }
                    let proposal = self.store.keys(account: account.stringValue, jid: jid.stringValue).contains { $0.serverProposal == true }
                    finish(.failure(OpenPGPCrypto.Failure(proposal ? "A public key was found on a keyserver. Open this contact's PGP properties and confirm its assignment before using it." : "No usable public key is available for this contact. Link its email address or import its public key.")))
                }
            }
        }
        func seal() {
            self.queue.async {
                do {
                    guard let body = message.body, let target = message.to?.bareJid,
                          message.lastMessageCorrectionId == nil else { throw OpenPGPCrypto.Failure("Classic OpenPGP does not support authenticated message corrections.") }
                    var keys = try self.store.legacyRecipients(account: account.stringValue, jid: account.stringValue)
                    for jid in recipients where jid != account { keys += try self.store.legacyRecipients(account: account.stringValue, jid: jid.stringValue) }
                    let result = try OpenPGPCrypto.execute(.init(operation: "encryptLegacy", account: account.stringValue, recipient: target.stringValue, recipients: recipients.map { $0.stringValue }, key: self.store.activeSecret(account: account.stringValue), publicKeys: keys, body: body))
                    guard let data = result.data else { throw OpenPGPCrypto.Failure("Classic OpenPGP encryption failed") }
                    lock.lock()
                    guard !finished else { lock.unlock(); return }
                    // Commit the stanza only while this request still owns it.
                    // A timed-out discovery must never emit a late message.
                    finished = true
                    message.element.removeChildren { !["origin-id", "request", "markable"].contains($0.name) }
                    message.body = "This message is encrypted with OpenPGP."
                    message.addChild(Element(name: "x", cdata: data.base64EncodedString(), xmlns: Self.namespace))
                    do {
                        try OpenPGPArchiveStore.shared.record(message: message, ciphertext: data, account: account, sender: account, timestamp: Date())
                        lock.unlock(); completion(.success(message))
                    } catch { lock.unlock(); completion(.failure(error)) }
                } catch { finish(.failure(error)) }
            }
        }
        // A second own device may have published a new key since login. Fetch
        // the complete own publication before sealing, within the same timeout.
        OpenPGPService.shared.fetch(client: client, jid: account) { result in
            guard active() else { return }
            switch result {
            case .success: collect(0)
            case .failure(let error): finish(.failure(error))
            }
        }
    }

    func decode(message: Message, account: BareJID, timestamp: Date) throws -> OpenPGPCrypto.Response {
        guard message.getChildren(name: "x", xmlns: Self.namespace).count == 1,
              let text = message.findChild(name: "x", xmlns: Self.namespace)?.value,
              let data = OpenPGPLegacyPayload.decode(text), let destination = message.to?.bareJid else { throw OpenPGPCrypto.Failure("Invalid classic OpenPGP message") }
        var sender = message.from?.bareJid
        if message.type == .groupchat, let room = message.from?.bareJid {
            sender = message.findChild(name: "x", xmlns: "http://jabber.org/protocol/muc#user")?.findChild(name: "item")?.getAttribute("jid").map { JID($0).bareJid }
                ?? XmppService.instance.getClient(for: account).flatMap { DBChatStore.instance.room(for: $0, with: room)?.occupant(nickname: message.from?.resource ?? "")?.jid?.bareJid }
        }
        guard let identity = sender else { throw OpenPGPCrypto.Failure("The group's real sender JID is unavailable") }
        try OpenPGPArchiveStore.shared.record(message: message, ciphertext: data, account: account, sender: identity, timestamp: timestamp)
        let keys = store.keys(account: account.stringValue, jid: identity.stringValue).filter { $0.trusted }
        if keys.isEmpty, let client = XmppService.instance.getClient(for: account) { prepare(client: client, jid: identity) {} }
        return try OpenPGPCrypto.execute(.init(operation: "decryptLegacy", sender: identity.stringValue, recipient: destination.stringValue, secretKeys: store.secrets(account: account.stringValue), publicKeys: keys.map { .init(jid: identity.stringValue, data: $0.data) }, data: data, verificationTime: Int64(timestamp.timeIntervalSince1970)))
    }

    /// Use only this account's private keys, and only the actual author's
    /// assigned public keys. Unsigned files are supported like legacy text.
    func decryptAttachment(file: URL, item: ConversationEntry) throws -> Data {
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= OpenPGPLegacyPayload.maxAttachmentCiphertext else {
            throw OpenPGPCrypto.Failure("OpenPGP attachment is too large")
        }
        let identity: BareJID?
        if item.state.direction == .outgoing { identity = item.conversation.account }
        else {
            switch item.sender {
            case .buddy: identity = item.conversation.jid
            case .occupant(_, let jid), .participant(_, _, let jid): identity = jid
            default: identity = nil
            }
        }
        // An unknown group author can still send unsigned encrypted files.
        // No room/contact key is substituted for an unknown author's signature.
        let sender = identity?.stringValue ?? item.conversation.jid.stringValue
        let keys = identity.map { store.keys(account: item.conversation.account.stringValue, jid: $0.stringValue).filter { $0.trusted } } ?? []
        let result = try OpenPGPCrypto.execute(.init(operation: "decryptLegacyAttachment", sender: sender,
            recipient: item.conversation.account.stringValue,
            secretKeys: store.secrets(account: item.conversation.account.stringValue),
            publicKeys: keys.map { .init(jid: sender, data: $0.data) }, data: Data(contentsOf: file)))
        guard let data = result.data else { throw OpenPGPCrypto.Failure("OpenPGP attachment decryption failed") }
        return data
    }

    func presenceSignature(account: BareJID, status: String?) -> Element? {
        guard let key = try? store.activeSecret(account: account.stringValue),
              let result = try? OpenPGPCrypto.execute(.init(operation: "signLegacyPresence", account: account.stringValue, key: key, data: Data((status ?? "").utf8))),
              let signature = result.data else { return nil }
        return Element(name: "x", cdata: signature.base64EncodedString(), xmlns: "jabber:x:signed")
    }
}
