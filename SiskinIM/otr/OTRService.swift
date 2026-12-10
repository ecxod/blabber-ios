import Foundation
import Martin
import Combine

final class OTRService {
    static let shared = OTRService()
    static let changed = Notification.Name("BlabberOTRSessionChanged")
    struct Key: Hashable { let account: BareJID; let peer: BareJID }
    struct Snapshot {
        var resource: JID?
        var ownFingerprint: String?
        var peerFingerprint: String?
        var secure = false
        var verified = false
        var smp: String?
        var question: String?
        var error: String?
        var offered = false
        var title: String {
            if verified && secure { return NSLocalizedString("OTR · identity verified", comment: "OTR status") }
            if secure { return NSLocalizedString("OTR · compare fingerprints", comment: "OTR status") }
            if let error = error { return error }
            return NSLocalizedString(resource == nil ? "No OTR session" : "Establishing OTR session…", comment: "OTR status")
        }
    }
    private final class Connection {
        weak var client: XMPPClient?
        let epoch = UUID().uuidString
        init(_ client: XMPPClient) { self.client = client }
    }
    private final class Decoded {
        weak var message: Message?
        let body: String
        let fingerprint: String
        init(_ message: Message, body: String, fingerprint: String) { self.message = message; self.body = body; self.fingerprint = fingerprint }
    }
    private let queue = DispatchQueue(label: "blabber.otr.sessions", qos: .userInitiated)
    private let queueKey = DispatchSpecificKey<Bool>()
    private var connections = [BareJID: Connection]()
    private var states = [Key: Snapshot]()
    private var offers = [Key: Set<JID>]()
    private var identityErrors = [BareJID: String]()
    private var deadlines = [Key: UUID]()
    private let cacheLock = NSLock()
    private var decoded = [ObjectIdentifier: Decoded]()
    private let store = OTRKeyStore.shared
    private init() { queue.setSpecific(key: queueKey, value: true) }
    private func sync<T>(_ action: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) == true { return action() }
        return queue.sync(execute: action)
    }
    func snapshot(account: BareJID, peer: BareJID) -> Snapshot {
        sync { states[Key(account: account, peer: peer)] ?? Snapshot(ownFingerprint: store.fingerprint(account: account.stringValue)) }
    }
    func resources(account: BareJID, peer: BareJID) -> [JID] {
        var values = sync { offers[Key(account: account, peer: peer)] ?? [] }
        if let client = XmppService.instance.getClient(for: account) {
            for presence in PresenceStore.instance.presences(for: peer, context: client) {
                if let from = presence.from, OTRWirePolicy.fullPeer(from.stringValue, account: account.stringValue) { values.insert(from) }
            }
        }
        if let current = snapshot(account: account, peer: peer).resource { values.insert(current) }
        return values.sorted { $0.stringValue < $1.stringValue }
    }
    func register(for client: XMPPClient, subscriptions: inout Set<AnyCancellable>) {
        let account = client.userBareJid
        client.$state.receive(on: queue).sink { [weak self, weak client] state in
            guard let self = self, let client = client else { return }
            switch state {
            case .connected:
                if self.connections[account]?.client !== client { self.reset(account: account); self.connections[account] = Connection(client) }
            case .disconnected:
                if self.connections[account]?.client === client { self.reset(account: account) }
            default: break
            }
        }.store(in: &subscriptions)
        PresenceStore.instance.bestPresenceEvents.receive(on: queue).sink { [weak self, weak client] event in
            guard let self = self, let client = client, event.account == account else { return }
            let key = Key(account: account, peer: event.jid)
            if let resource = self.states[key]?.resource,
               PresenceStore.instance.presence(for: resource, context: client) == nil {
                self.endOnQueue(key, notify: false)
            }
        }.store(in: &subscriptions)
    }
    private func reset(account: BareJID) {
        _ = try? OTRCrypto.execute(.init(operation: "reset", account: account.stringValue))
        connections.removeValue(forKey: account)
        deadlines = deadlines.filter { $0.key.account != account }
        for key in states.keys.filter({ $0.account == account }) {
            states[key] = Snapshot(ownFingerprint: store.fingerprint(account: account.stringValue))
            publish(key)
        }
        offers = offers.filter { $0.key.account != account }
    }
    private func live(_ account: BareJID) throws -> (XMPPClient, String) {
        guard let value = connections[account], let client = value.client, client.isConnected else {
            throw OTRCrypto.Failure(message: "Connect this account to use OTR.")
        }
        return (client, value.epoch)
    }
    private func identity(_ account: BareJID) throws -> Data {
        if let bytes = try store.identity(account: account.stringValue) {
            let info = try OTRCrypto.execute(.init(operation: "identityInfo", account: account.stringValue, key: bytes))
            guard let fingerprint = info.ownFingerprint else { throw OTRCrypto.Failure(message: "OTR identity is unavailable") }
            store.updateFingerprint(fingerprint, account: account.stringValue)
            return bytes
        }
        let created = try OTRCrypto.execute(.init(operation: "identity", account: account.stringValue))
        guard let bytes = created.key, let fingerprint = created.ownFingerprint else { throw OTRCrypto.Failure(message: "OTR identity is unavailable") }
        try store.save(identity: bytes, fingerprint: fingerprint, account: account.stringValue)
        return bytes
    }
    func identityError(account: BareJID) -> String? { sync { identityErrors[account] } }
    func prepareIdentity(account: BareJID) {
        queue.async {
            do {
                var secret = try self.identity(account)
                secret.resetBytes(in: secret.startIndex..<secret.endIndex)
                self.identityErrors.removeValue(forKey: account)
            } catch { self.identityErrors[account] = error.localizedDescription }
            DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil) }
        }
    }
    private func operation(_ operation: String, key: Key, resource: JID, message: String? = nil, secret: Data? = nil, question: String? = nil) throws -> OTRCrypto.Response {
        let (_, epoch) = try live(key.account)
        return try OTRCrypto.execute(.init(operation: operation, account: key.account.stringValue, peer: resource.stringValue, epoch: epoch, message: message, secret: secret, question: question))
    }
    private func opened(_ key: Key, resource: JID) throws {
        let (_, epoch) = try live(key.account)
        guard resource.bareJid == key.peer, OTRWirePolicy.fullPeer(resource.stringValue, account: key.account.stringValue) else {
            throw OTRCrypto.Failure(message: "Choose an online device for the OTR session.")
        }
        if states[key]?.resource == resource, let current = try? operation("status", key: key, resource: resource) {
            update(key, resource: resource, response: current); return
        }
        var bytes = try identity(key.account)
        defer { bytes.resetBytes(in: bytes.startIndex..<bytes.endIndex) }
        let response = try OTRCrypto.execute(.init(operation: "open", account: key.account.stringValue, peer: resource.stringValue, epoch: epoch, key: bytes))
        let newSession = states[key]?.resource == nil
        update(key, resource: resource, response: response)
        if newSession { deadline(key, resource: resource, epoch: epoch) }
    }
    private func deadline(_ key: Key, resource: JID, epoch: String) {
        let token = UUID(); deadlines[key] = token
        queue.asyncAfter(deadline: .now() + 35) {
            guard self.deadlines[key] == token, self.connections[key.account]?.epoch == epoch,
                  self.states[key]?.resource == resource, self.states[key]?.secure != true else { return }
            self.endOnQueue(key, notify: true)
            self.failure(OTRCrypto.Failure(message: "The peer did not complete OTR. Check their app and try again."), key: key)
        }
    }
    func start(account: BareJID, resource: JID) {
        queue.async {
            let key = Key(account: account, peer: resource.bareJid)
            do {
                if let old = self.states[key]?.resource, old != resource { self.endOnQueue(key, notify: true) }
                try self.opened(key, resource: resource)
                let result = try self.operation("query", key: key, resource: resource)
                self.update(key, resource: resource, response: result)
                try self.inject(result.messages ?? [], key: key, resource: resource)
            } catch { self.failure(error, key: key) }
        }
    }
    func offered(account: BareJID, from resource: JID) {
        queue.async {
            guard OTRWirePolicy.fullPeer(resource.stringValue, account: account.stringValue) else { return }
            let key = Key(account: account, peer: resource.bareJid)
            self.offers[key, default: []].insert(resource)
            var value = self.states[key] ?? Snapshot()
            value.offered = true
            self.states[key] = value
            self.publish(key)
        }
    }
    func receive(_ message: Message, account: BareJID, deliver: @escaping (Message) -> Void) {
        guard let resource = message.from, let body = message.body else { return }
        queue.async {
            let key = Key(account: account, peer: resource.bareJid)
            do {
                let (client, epoch) = try self.live(account)
                if let target = message.to {
                    guard target.bareJid == account else { return }
                    if let resource = target.resource, let expected = client.boundJid?.resource, resource != expected { return }
                }
                guard let chat = DBChatStore.instance.conversation(for: account, with: key.peer) as? Chat,
                      chat.options.encryption == .otr, !chat.isSelfChat else {
                    self.offered(account: account, from: resource); return
                }
                if let selected = self.states[key]?.resource, selected != resource { return }
                try self.opened(key, resource: resource)
                let result = try self.operation("receive", key: key, resource: resource, message: body)
                guard self.connections[account]?.epoch == epoch, client.isConnected else { return }
                self.update(key, resource: resource, response: result)
                try self.inject(result.messages ?? [], key: key, resource: resource)
                guard let plain = result.body, !plain.isEmpty, let fingerprint = result.peerFingerprint else { return }
                // Unsigned outer XML must never act as a correction, reaction,
                // retraction, attachment URL or chat marker on decrypted OTR text.
                let clean = Message()
                clean.type = .chat; clean.from = resource; clean.to = JID(account)
                clean.id = message.id ?? UUID().uuidString; clean.body = plain
                let verified = self.store.isVerified(fingerprint, account: account.stringValue, peer: key.peer.stringValue)
                self.cacheLock.lock()
                self.decoded = self.decoded.filter { $0.value.message != nil }
                if self.decoded.count >= 128 { self.decoded.removeAll() }
                self.decoded[ObjectIdentifier(clean)] = Decoded(clean, body: plain, fingerprint: "otr:" + (verified ? "" : "unverified:") + fingerprint)
                self.cacheLock.unlock()
                deliver(clean)
                if Settings.confirmMessages && chat.options.confirmMessages, let receipt = message.messageDelivery, case .request = receipt, let id = message.id {
                    let ack = Message(); ack.to = resource; ack.type = .chat; ack.id = UUID().uuidString
                    ack.messageDelivery = .received(id: id)
                    Self.decorate(ack, encrypted: false)
                    client.writer.write(ack)
                }
            } catch { self.failure(error, key: key) }
        }
    }
    func isDecoded(_ message: Message) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        return decoded[ObjectIdentifier(message)]?.message === message
    }
    func takeDecoded(_ message: Message) -> (String, ConversationEntryEncryption)? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        guard let item = decoded.removeValue(forKey: ObjectIdentifier(message)), item.message === message else { return nil }
        return (item.body, .decrypted(fingerprint: item.fingerprint))
    }
    func send(_ message: Message, account: BareJID, peer: BareJID, completion: @escaping (Result<Void, XMPPError>) -> Void) {
        queue.async {
            let key = Key(account: account, peer: peer)
            do {
                let (client, epoch) = try self.live(account)
                guard message.oob == nil, message.lastMessageCorrectionId == nil,
                      let state = self.states[key], state.secure, state.verified, let resource = state.resource,
                      let fingerprint = state.peerFingerprint else {
                    throw OTRCrypto.Failure(message: "Start OTR and verify the peer's fingerprint before sending.")
                }
                let current = try self.operation("status", key: key, resource: resource)
                guard current.secure, current.peerFingerprint == fingerprint else { throw OTRCrypto.Failure(message: "The OTR session changed. Verify it again.") }
                let result = try self.operation("send", key: key, resource: resource, message: message.body ?? "")
                self.update(key, resource: resource, response: result)
                let frames = result.messages ?? []
                guard !frames.isEmpty else { throw OTRCrypto.Failure(message: "OTR operation failed.") }
                var remaining = frames.count
                var failure: XMPPError?
                for (index, frame) in frames.enumerated() {
                    let wire = Self.wire(frame, resource: resource, id: index == frames.count - 1 ? message.id : nil)
                    if index == frames.count - 1, Settings.confirmMessages, let receipt = message.messageDelivery, case .request = receipt { wire.messageDelivery = .request }
                    client.writer.write(wire) { result in
                        self.queue.async {
                            if case .failure(let error) = result { failure = error }
                            if self.connections[account]?.epoch != epoch { failure = .gone(nil) }
                            remaining -= 1
                            if remaining == 0 { completion(failure.map { .failure($0) } ?? .success(())) }
                        }
                    }
                }
            } catch { self.failure(error, key: key); completion(.failure(.unexpected_request(error.localizedDescription))) }
        }
    }
    func confirmFingerprint(account: BareJID, peer: BareJID, expected: String) {
        queue.async {
            let key = Key(account: account, peer: peer)
            guard let state = self.states[key], state.secure, state.peerFingerprint == expected, let resource = state.resource,
                  let current = try? self.operation("status", key: key, resource: resource), current.secure, current.peerFingerprint == expected else { return }
            self.store.verify(expected, account: account.stringValue, peer: peer.stringValue)
            self.update(key, resource: resource, response: current)
        }
    }
    func authenticate(account: BareJID, peer: BareJID, secret: String, question: String?, answer: Bool) {
        queue.async {
            let key = Key(account: account, peer: peer)
            do {
                guard let resource = self.states[key]?.resource else { throw OTRCrypto.Failure(message: "Start a new OTR session") }
                var bytes = Data(secret.utf8); defer { bytes.resetBytes(in: bytes.startIndex..<bytes.endIndex) }
                let result = try self.operation(answer ? "answer" : "authenticate", key: key, resource: resource, secret: bytes, question: question)
                self.update(key, resource: resource, response: result)
                try self.inject(result.messages ?? [], key: key, resource: resource)
            } catch { self.failure(error, key: key) }
        }
    }
    func end(account: BareJID, peer: BareJID) { queue.async { self.endOnQueue(Key(account: account, peer: peer), notify: true) } }
    private func endOnQueue(_ key: Key, notify: Bool) {
        deadlines.removeValue(forKey: key)
        if let resource = states[key]?.resource, let result = try? operation("end", key: key, resource: resource), notify {
            try? inject(result.messages ?? [], key: key, resource: resource)
        }
        states[key] = Snapshot(ownFingerprint: store.fingerprint(account: key.account.stringValue))
        publish(key)
    }
    private func update(_ key: Key, resource: JID, response: OTRCrypto.Response) {
        if response.smp == "verified", response.secure, let fingerprint = response.peerFingerprint, response.smpFingerprint == fingerprint {
            store.verify(fingerprint, account: key.account.stringValue, peer: key.peer.stringValue)
        }
        states[key] = Snapshot(resource: resource, ownFingerprint: response.ownFingerprint,
                               peerFingerprint: response.peerFingerprint, secure: response.secure,
                               verified: response.peerFingerprint.map { store.isVerified($0, account: key.account.stringValue, peer: key.peer.stringValue) } ?? false,
                               smp: response.smp, question: response.question)
        publish(key)
    }
    private func failure(_ error: Error, key: Key) {
        var state = states[key] ?? Snapshot()
        if let resource = state.resource, let current = try? operation("status", key: key, resource: resource) {
            state.secure = current.secure
            state.peerFingerprint = current.peerFingerprint
            state.verified = current.peerFingerprint.map { store.isVerified($0, account: key.account.stringValue, peer: key.peer.stringValue) } ?? false
        } else { state.secure = false; state.verified = false }
        state.error = error.localizedDescription
        states[key] = state
        publish(key)
    }
    private func publish(_ key: Key) {
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil, userInfo: ["account": key.account, "peer": key.peer]) }
    }
    private func inject(_ frames: [String], key: Key, resource: JID) throws {
        let (client, _) = try live(key.account)
        for frame in frames { client.writer.write(Self.wire(frame, resource: resource)) }
    }
    private static func wire(_ body: String, resource: JID, id: String? = nil) -> Message {
        let message = Message(); message.to = resource; message.type = .chat
        message.id = id ?? UUID().uuidString; message.body = body
        decorate(message, encrypted: true)
        return message
    }
    static func decorate(_ message: Message, encrypted: Bool) {
        message.addChild(Element(name: "no-copy", xmlns: "urn:xmpp:hints"))
        message.addChild(Element(name: "no-permanent-store", xmlns: "urn:xmpp:hints"))
        message.addChild(Element(name: "private", xmlns: "urn:xmpp:carbons:2"))
        if encrypted {
            let encryption = Element(name: "encryption", xmlns: "urn:xmpp:eme:0")
            encryption.setAttribute("namespace", value: OTRWirePolicy.namespace)
            encryption.setAttribute("name", value: "OTR")
            message.addChild(encryption)
        }
    }
}
