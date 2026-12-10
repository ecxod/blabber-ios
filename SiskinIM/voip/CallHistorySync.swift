import Foundation
import Martin
import Combine

/// XEP-0223 owner-only PEP storage. No call contents, addresses or credentials.
final class CallHistoryModule: XmppModuleBase, XmppModule {
    static let ID = "urn:xmpp:blabber:call-history:0"
    let criteria = Criteria.name("message").add(Criteria.name("event", xmlns: "http://jabber.org/protocol/pubsub#event").add(Criteria.name("items", attributes: ["node": CallHistoryModule.ID])))
    let features = [CallHistoryModule.ID + "+notify"]
    func process(stanza: Stanza) throws {
        guard let client = context as? XMPPClient, stanza.from?.bareJid == client.userBareJid else { return }
        // Refresh from the authenticated server; unsolicited payloads never enter the store.
        CallHistorySync.shared.refresh(client: client)
    }
}

final class CallHistorySync: XmppServiceExtension {
    static let shared = CallHistorySync()
    static let changed = Notification.Name("BlabberCallHistorySyncChanged")
    private static let pubsub = "http://jabber.org/protocol/pubsub"
    private static let owner = pubsub + "#owner"
    private static let rsm = "http://jabber.org/protocol/rsm"
    private let queue = DispatchQueue(label: "blabber.call-history.sync")
    private var connections = [BareJID: UUID]()
    private var capacities = [BareJID: Int]()
    private var knownItems = [BareJID: Set<UUID>]()
    private var running = Set<BareJID>()
    private var again = Set<BareJID>()
    private var messages = [BareJID: String]()
    private let messageLock = NSLock()
    private let store: CallHistoryStore
    private var observer: AnyCancellable?
    init(store: CallHistoryStore = .shared) {
        self.store = store
        observer = NotificationCenter.default.publisher(for: CallHistoryStore.changed).receive(on: queue).sink { [weak self] _ in
            guard let self = self else { return }
            for account in self.connections.keys where !self.store.pendingRecords(account: account.stringValue).isEmpty {
                if let client = XmppService.instance.getClient(for: account) { self.refresh(client: client) }
            }
        }
    }
    func status(account: BareJID) -> String {
        messageLock.lock(); defer { messageLock.unlock() }
        return messages[account] ?? NSLocalizedString("Call history: waiting for a connection.", comment: "call sync")
    }
    private func status(_ text: String, account: BareJID) {
        messageLock.lock(); let old = messages[account]; messages[account] = text; messageLock.unlock()
        if old != text { DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil) } }
    }
    func register(for client: XMPPClient, cancellables: inout Set<AnyCancellable>) {
        client.module(.pubsub).itemsEvents.receive(on: queue).sink { [weak self, weak client] event in
            guard let self = self, let client = client, event.node == CallHistoryModule.ID, event.message.from?.bareJid == client.userBareJid else { return }
            self.refresh(client: client)
        }.store(in: &cancellables)
        client.$state.receive(on: queue).sink { [weak self, weak client] state in
            guard let self = self, let client = client else { return }
            self.connectionChanged(client: client, state: state)
        }.store(in: &cancellables)
    }
    func connectionChanged(client: XMPPClient, state: XMPPClient.State) {
        queue.async {
            let account = client.userBareJid
            switch state {
            case .connected:
                self.connections[account] = UUID()
                self.running.remove(account)
                self.refresh(client: client)
            case .disconnected:
                self.connections.removeValue(forKey: account)
                self.running.remove(account); self.again.remove(account)
                self.status(NSLocalizedString("Call history: waiting for a connection.", comment: "call sync"), account: account)
            default: break
            }
        }
    }
    func refresh(client: XMPPClient) {
        queue.async {
            let account = client.userBareJid
            guard client.isConnected, let epoch = self.connections[account] else { return }
            if self.running.contains(account) { self.again.insert(account); return }
            self.running.insert(account)
            self.status(NSLocalizedString("Synchronizing call history…", comment: "call sync"), account: account)
            self.ensurePrivate(client: client, epoch: epoch) { result in
                switch result {
                case .failure: self.finish(client: client, epoch: epoch, success: false)
                case .success:
                    self.fetch(client: client, epoch: epoch, after: nil, cursors: [], records: [], bytes: 0) { result in
                        switch result {
                        case .failure: self.finish(client: client, epoch: epoch, success: false)
                        case .success(let records):
                            guard self.store.merge(records, account: account.stringValue) else { self.finish(client: client, epoch: epoch, success: false); return }
                            let serverIDs = Set(records.map { $0.id })
                            self.knownItems[account] = serverIDs
                            self.store.reconcile(serverIDs: serverIDs, account: account.stringValue)
                            if let capacity = self.capacities[account], serverIDs.union(self.store.pendingRecords(account: account.stringValue).map { $0.id }).count >= capacity {
                                self.finish(client: client, epoch: epoch, success: false, capacityReached: true)
                                return
                            }
                            self.upload(client: client, epoch: epoch)
                        }
                    }
                }
            }
        }
    }
    private func live(_ client: XMPPClient, _ epoch: UUID) -> Bool {
        client.isConnected && AccountManager.getAccount(for: client.userBareJid) != nil && connections[client.userBareJid] == epoch && XmppService.instance.getClient(for: client.userBareJid) === client
    }
    private func finish(client: XMPPClient, epoch: UUID, success: Bool, capacityReached: Bool = false) {
        guard live(client, epoch) else { return }
        let account = client.userBareJid
        running.remove(account)
        status(NSLocalizedString(capacityReached ? "Your server's call history storage limit has been reached. Pending changes are kept on this device. Increase the server limit to synchronize the complete list." : (success ? "Call history is synchronized privately with your server. Deletions apply to all your devices." : "Call history could not be synchronized. Your local history and pending changes are kept. The server must support persistent, owner-only storage."), comment: "call sync"), account: account)
        let repeatNow = success && again.remove(account) != nil
        // Retry on a bounded timer as well as reconnect, foreground and PEP notifications.
        guard repeatNow || !success else { return }
        queue.asyncAfter(deadline: .now() + (repeatNow ? 1 : 60)) { [weak self, weak client] in
            guard let self = self, let client = client, self.live(client, epoch), !self.running.contains(account) else { return }
            self.refresh(client: client)
        }
    }
    private func request(client: XMPPClient, epoch: UUID, type: StanzaType, namespace: String = CallHistorySync.pubsub, children: [Element], completion: @escaping (Result<Iq, XMPPError>) -> Void) {
        guard live(client, epoch) else { return }
        let iq = Iq(); iq.type = type; iq.to = JID(client.userBareJid)
        iq.addChild(self.xml(name: "pubsub", xmlns: namespace, children: children))
        client.writer.write(iq, completionHandler: { (result: Result<Iq, XMPPError>) in
            self.queue.async {
                guard self.live(client, epoch) else { return }
                completion(result)
            }
        })
    }
    private func xml(name: String, cdata: String? = nil, xmlns: String? = nil, attributes: [String: String] = [:], children: [Element] = []) -> Element {
        let element = Element(name: name, cdata: cdata, attributes: attributes)
        if let xmlns = xmlns { element.xmlns = xmlns }
        element.addChildren(children)
        return element
    }
    private func form(_ fields: [String: String], type: String) -> Element {
        let form = self.xml(name: "x", xmlns: "jabber:x:data", attributes: ["type": "submit"])
        for (name, value) in (["FORM_TYPE": type].merging(fields) { _, rhs in rhs }).sorted(by: { $0.key < $1.key }) {
            form.addChild(self.xml(name: "field", attributes: name == "FORM_TYPE" ? ["var": name, "type": "hidden"] : ["var": name], children: [self.xml(name: "value", cdata: value)]))
        }
        return form
    }
    private var privateFields: [String: String] {
        ["pubsub#access_model": "whitelist", "pubsub#publish_model": "publishers", "pubsub#persist_items": "true", "pubsub#max_items": "max", "pubsub#item_expire": "max", "pubsub#deliver_payloads": "true", "pubsub#send_last_published_item": "never"]
    }
    private func ensurePrivate(client: XMPPClient, epoch: UUID, completion: @escaping (Result<Void, XMPPError>) -> Void) {
        let create = self.xml(name: "create", attributes: ["node": CallHistoryModule.ID])
        let configure = self.xml(name: "configure", children: [form(privateFields, type: Self.pubsub + "#node_config")])
        request(client: client, epoch: epoch, type: .set, children: [create, configure]) { result in
            if case .failure(let error) = result, error.errorCondition != .conflict { completion(.failure(error)); return }
            self.request(client: client, epoch: epoch, type: .get, namespace: Self.owner, children: [self.xml(name: "configure", attributes: ["node": CallHistoryModule.ID])]) { result in
                do {
                    let stanza = try result.get()
                    guard let config = stanza.findChild(name: "pubsub", xmlns: Self.owner)?.findChild(name: "configure"), config.getAttribute("node") == CallHistoryModule.ID,
                          let x = config.findChild(name: "x", xmlns: "jabber:x:data") else { throw XMPPError.not_acceptable() }
                    var values = [String: String]()
                    self.capacities.removeValue(forKey: client.userBareJid)
                    for field in x.getChildren(name: "field") where field.getAttribute("var") == "pubsub#max_items" {
                        if let maximum = field.findChild(name: "validate", xmlns: "http://jabber.org/protocol/xdata-validate")?.findChild(name: "range")?.getAttribute("max").flatMap(Int.init), maximum > 0 {
                            self.capacities[client.userBareJid] = maximum
                        }
                    }
                    for field in x.getChildren(name: "field") { if let name = field.getAttribute("var"), let value = field.findChild(name: "value")?.value { values[name] = value } }
                    guard values["pubsub#access_model"] == "whitelist", values["pubsub#publish_model"] == "publishers",
                          ["true", "1"].contains(values["pubsub#persist_items"] ?? ""), values["pubsub#max_items"] == "max",
                          values["pubsub#item_expire"] == nil || values["pubsub#item_expire"] == "max" || values["pubsub#item_expire"] == "0",
                          !["true", "1"].contains(values["pubsub#purge_offline"] ?? "false") else { throw XMPPError.not_acceptable() }
                    self.checkAffiliations(client: client, epoch: epoch, completion: completion)
                } catch { completion(.failure((error as? XMPPError) ?? .not_acceptable())) }
            }
        }
    }
    private func checkAffiliations(client: XMPPClient, epoch: UUID, completion: @escaping (Result<Void, XMPPError>) -> Void) {
        request(client: client, epoch: epoch, type: .get, namespace: Self.owner, children: [self.xml(name: "affiliations", attributes: ["node": CallHistoryModule.ID])]) { result in
            do {
                let stanza = try result.get()
                guard let list = stanza.findChild(name: "pubsub", xmlns: Self.owner)?.findChild(name: "affiliations"), list.getAttribute("node") == CallHistoryModule.ID else { throw XMPPError.not_acceptable() }
                let affiliations = list.getChildren(name: "affiliation")
                // PEP account ownership may be implicit (e.g. Prosody). The successful
                // owner-only query proves management access; reject every foreign grant.
                guard affiliations.allSatisfy({ item in
                    guard let jid = item.getAttribute("jid"), let affiliation = item.getAttribute("affiliation") else { return false }
                    return BareJID(jid) == client.userBareJid || ["none", "outcast"].contains(affiliation)
                }) else { throw XMPPError.forbidden() }
                completion(.success(()))
            } catch { completion(.failure((error as? XMPPError) ?? .not_acceptable())) }
        }
    }
    private func fetch(client: XMPPClient, epoch: UUID, after: String?, cursors: Set<String>, records: [CallHistoryStore.SyncRecord], bytes: Int, completion: @escaping (Result<[CallHistoryStore.SyncRecord], XMPPError>) -> Void) {
        let items = self.xml(name: "items", attributes: ["node": CallHistoryModule.ID])
        let page = self.xml(name: "set", xmlns: Self.rsm, children: [self.xml(name: "max", cdata: "200")])
        if let after = after { page.addChild(self.xml(name: "after", cdata: after)) }
        request(client: client, epoch: epoch, type: .get, children: [items, page]) { result in
            do {
                let stanza = try result.get()
                guard let pubsub = stanza.findChild(name: "pubsub", xmlns: Self.pubsub), let items = pubsub.findChild(name: "items"), items.getAttribute("node") == CallHistoryModule.ID else { throw XMPPError.not_acceptable() }
                let elements = items.getChildren(name: "item")
                var collected = records; var total = bytes
                for item in elements {
                    guard let text = item.findChild(name: "record", xmlns: CallHistoryModule.ID)?.value, text.utf8.count <= 16 * 1024,
                          let data = Data(base64Encoded: text), data.count <= 12 * 1024 else { throw XMPPError.not_acceptable() }
                    total += data.count
                    guard total <= 16 * 1024 * 1024, collected.count < 10000 else { throw XMPPError.resource_constraint() }
                    let record = try JSONDecoder().decode(CallHistoryStore.SyncRecord.self, from: data)
                    guard item.getAttribute("id") == record.id.uuidString, CallHistoryStore.valid(record, account: client.userBareJid.stringValue) else { throw XMPPError.not_acceptable() }
                    collected.append(record)
                }
                if let set = pubsub.findChild(name: "set", xmlns: Self.rsm), !elements.isEmpty, let last = set.findChild(name: "last")?.value {
                    if let count = set.findChild(name: "count")?.value.flatMap(Int.init), collected.count >= count { completion(.success(collected)); return }
                    guard !cursors.contains(last) else { throw XMPPError.not_acceptable() }
                    self.fetch(client: client, epoch: epoch, after: last, cursors: cursors.union([last]), records: collected, bytes: total, completion: completion)
                } else { completion(.success(collected)) }
            } catch { completion(.failure((error as? XMPPError) ?? .not_acceptable())) }
        }
    }
    private func upload(client: XMPPClient, epoch: UUID) {
        guard live(client, epoch) else { return }
        let account = client.userBareJid.stringValue
        guard !store.storageUnavailable else { finish(client: client, epoch: epoch, success: false); return }
        guard let record = store.pendingRecords(account: account).first else { finish(client: client, epoch: epoch, success: true); return }
        if let capacity = capacities[client.userBareJid], !knownItems[client.userBareJid, default: []].contains(record.id), knownItems[client.userBareJid, default: []].count + 1 >= capacity {
            finish(client: client, epoch: epoch, success: false, capacityReached: true); return
        }
        do {
            let bytes = try JSONEncoder().encode(record)
            guard bytes.count <= 12 * 1024 else { throw XMPPError.resource_constraint() }
            let item = self.xml(name: "item", attributes: ["id": record.id.uuidString], children: [self.xml(name: "record", cdata: bytes.base64EncodedString(), xmlns: CallHistoryModule.ID)])
            let publish = self.xml(name: "publish", attributes: ["node": CallHistoryModule.ID], children: [item])
            let options = self.xml(name: "publish-options", children: [form(["pubsub#access_model": "whitelist", "pubsub#publish_model": "publishers", "pubsub#persist_items": "true", "pubsub#max_items": "max"], type: Self.pubsub + "#publish-options")])
            request(client: client, epoch: epoch, type: .set, children: [publish, options]) { result in
                switch result {
                case .success:
                    self.knownItems[client.userBareJid, default: []].insert(record.id)
                    self.store.acknowledge(record.id, account: account); self.upload(client: client, epoch: epoch)
                case .failure: self.finish(client: client, epoch: epoch, success: false)
                }
            }
        } catch { finish(client: client, epoch: epoch, success: false) }
    }
}
