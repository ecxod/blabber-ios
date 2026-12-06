import Foundation
import Martin

final class OpenPGPModule: XmppModuleBase, XmppModule {
    static let ID = "urn:xmpp:openpgp:im:0";
    let criteria = Criteria.name("message").add(Criteria.name("event", xmlns: "http://jabber.org/protocol/pubsub#event").add(Criteria.name("items", attributes: ["node": OpenPGPService.metadata])));
    let features = [OpenPGPModule.ID, OpenPGPService.namespace, OpenPGPService.metadata + "+notify"];
    func process(stanza: Stanza) throws {
        guard let client = context as? XMPPClient, let from = stanza.from?.bareJid,
              let event = stanza.findChild(name: "event", xmlns: "http://jabber.org/protocol/pubsub#event"),
              event.children.contains(where: { $0.getAttribute("node") == OpenPGPService.metadata }) else { return };
        OpenPGPService.shared.fetch(client: client, jid: from) { _ in };
    }
}

final class OpenPGPService {
    static let shared = OpenPGPService();
    static let namespace = "urn:xmpp:openpgp:0";
    static let metadata = namespace + ":public-keys";
    private let queue = DispatchQueue(label: "de.xmpp.blabber.openpgp", qos: .userInitiated);
    private let store = OpenPGPKeyStore.shared;
    private let pubsub = "http://jabber.org/protocol/pubsub";
    private static func missingPublication(_ error: Error) -> Bool {
        guard let xmpp = error as? XMPPError else { return false };
        return xmpp.errorCondition == .item_not_found || xmpp.errorCondition == .feature_not_implemented;
    }

    private static func metadataDate(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter();
        if let date = parser.date(from: value) { return date };
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds];
        return parser.date(from: value);
    }
    private static func validFingerprint(_ value: String) -> Bool {
        return value.utf8.count == 40 && value.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) };
    }
    private func items(client: XMPPClient, jid: BareJID, node: String, completion: @escaping (Result<[Element], Error>) -> Void) {
        let iq = Iq(); iq.type = .get; iq.to = JID(jid);
        iq.addChild(Element(name: "pubsub", xmlns: pubsub, children: [Element(name: "items", attributes: ["node": node, "max_items": "1"])]));
        client.writer.write(iq, completionHandler: { result in
            completion(result.flatMap { stanza -> Result<[Element], XMPPError> in
                guard let items = stanza.findChild(name: "pubsub", xmlns: self.pubsub)?.findChild(name: "items"), items.getAttribute("node") == node else {
                    return .failure(.bad_request("Invalid OpenPGP PubSub response"));
                };
                return .success(items.getChildren(name: "item"));
            }.mapError { $0 as Error });
        });
    }
    func fetch(client: XMPPClient, jid: BareJID, completion: @escaping (Result<Void, Error>) -> Void) {
        let account = client.userBareJid.stringValue;
        items(client: client, jid: jid, node: Self.metadata) { result in
            self.queue.async {
                do {
                    let items: [Element];
                    do { items = try result.get() } catch {
                        if Self.missingPublication(error) {
                            try self.store.discover([], account: account, jid: jid.stringValue);
                            completion(.success(())); return;
                        };
                        throw error;
                    };
                    if items.isEmpty {
                        try self.store.discover([], account: account, jid: jid.stringValue);
                        completion(.success(())); return;
                    };
                    guard items.count == 1, let list = items[0].findChild(name: "public-keys-list", xmlns: Self.namespace) else {
                        throw OpenPGPCrypto.Failure("No valid OpenPGP key list was found for this contact.");
                    };
                    let entries = list.getChildren(name: "pubkey-metadata", xmlns: Self.namespace);
                    let fingerprints = try entries.map { entry -> String in
                        guard let fingerprint = entry.getAttribute("v4-fingerprint"),
                              Self.validFingerprint(fingerprint),
                              let date = entry.getAttribute("date"), Self.metadataDate(date) != nil else {
                            throw OpenPGPCrypto.Failure("Invalid OpenPGP public key metadata");
                        };
                        return fingerprint.uppercased();
                    };
                    guard fingerprints.count <= 64, Set(fingerprints).count == fingerprints.count else { throw OpenPGPCrypto.Failure("Invalid or oversized OpenPGP key list") };
                    self.fetchKeys(client: client, jid: jid, fingerprints: fingerprints, index: 0, results: []) { result in
                        do {
                            try self.store.discover(result.get(), account: account, jid: jid.stringValue);
                            OpenPGPArchiveStore.shared.retry(account: account);
                            completion(.success(()));
                        } catch { completion(.failure(error)) };
                    };
                } catch { completion(.failure(error)) };
            };
        };
    }
    /// Fetching is automatic; explicitly imported keys remain usable when the
    /// peer has no PEP publication. Network and malformed-key errors propagate.
    func ensurePublicKey(client: XMPPClient, jid: BareJID, completion: @escaping (Result<Void, Error>) -> Void) {
        fetch(client: client, jid: jid) { result in
            do {
                try result.get();
                _ = try self.store.recipients(account: client.userBareJid.stringValue, jid: jid.stringValue);
                completion(.success(()));
            } catch {
                if error is OpenPGPKeyStore.MissingPublicKey {
                    OpenPGPKeyserverSearch.shared.search(account: client.userBareJid.stringValue, jid: jid.stringValue) { completion(.failure(error)) }
                } else { completion(.failure(error)) }
            };
        };
    }
    private func fetchKeys(client: XMPPClient, jid: BareJID, fingerprints: [String], index: Int, results: [OpenPGPCrypto.Response], completion: @escaping (Result<[OpenPGPCrypto.Response], Error>) -> Void) {
        guard index < fingerprints.count else { completion(.success(results)); return };
        let fingerprint = fingerprints[index];
        let node = Self.metadata + ":" + fingerprint;
        let previousSize: Int = results.reduce(0) { total, key in total + (key.publicKey?.count ?? 0) };
        items(client: client, jid: jid, node: node) { (result: Result<[Element], Error>) in
            self.queue.async {
                do {
                    let inspected: OpenPGPCrypto.Response;
                    switch result {
                    case .success(let items):
                        if items.isEmpty {
                            guard let manual = self.store.keys(account: client.userBareJid.stringValue, jid: jid.stringValue).last(where: { $0.fingerprint == fingerprint && $0.manuallyImported == true }) else { throw OpenPGPKeyStore.MissingPublicKey(jid: jid.stringValue) };
                            inspected = try OpenPGPCrypto.execute(.init(operation: "inspect", account: jid.stringValue, key: manual.data));
                        } else {
                            inspected = try self.inspectPublicKey(items: items, jid: jid, fingerprint: fingerprint, previousSize: previousSize);
                        };
                    case .failure(let error):
                        guard Self.missingPublication(error) else { throw error };
                        guard let manual = self.store.keys(account: client.userBareJid.stringValue, jid: jid.stringValue).last(where: { $0.fingerprint == fingerprint && $0.manuallyImported == true }) else { throw OpenPGPKeyStore.MissingPublicKey(jid: jid.stringValue) };
                        inspected = try OpenPGPCrypto.execute(.init(operation: "inspect", account: jid.stringValue, key: manual.data));
                    };
                    guard inspected.fingerprint == fingerprint else { throw OpenPGPCrypto.Failure("The advertised OpenPGP fingerprint does not match the key") };
                    var collected = results;
                    collected.append(inspected);
                    self.fetchKeys(client: client, jid: jid, fingerprints: fingerprints, index: index + 1, results: collected, completion: completion);
                } catch { completion(.failure(error)) };
            };
        };
    }
    private func inspectPublicKey(items: [Element], jid: BareJID, fingerprint: String, previousSize: Int) throws -> OpenPGPCrypto.Response {
        guard items.count == 1, let pubkey = items[0].findChild(name: "pubkey", xmlns: Self.namespace),
              let text = pubkey.findChild(name: "data")?.value, text.utf8.count < 384 * 1024 else {
            throw OpenPGPCrypto.Failure("Invalid OpenPGP public key data");
        };
        let encoded = text.components(separatedBy: CharacterSet.whitespacesAndNewlines).joined();
        guard let data = Data(base64Encoded: encoded) else { throw OpenPGPCrypto.Failure("Invalid OpenPGP public key data") };
        guard data.count <= 256 * 1024, previousSize + data.count <= 4 * 1024 * 1024 else {
            throw OpenPGPCrypto.Failure("OpenPGP public keys are too large");
        };
        let request = OpenPGPCrypto.Request(operation: "inspect", account: jid.stringValue, key: data);
        let inspected = try OpenPGPCrypto.execute(request);
        guard inspected.fingerprint == fingerprint else { throw OpenPGPCrypto.Failure("The advertised OpenPGP fingerprint does not match the key") };
        return inspected;
    }
    private func publish(client: XMPPClient, node: String, payload: Element, id: String, completion: @escaping (Result<Void, Error>) -> Void) {
        let iq = Iq(); iq.type = .set; iq.to = JID(client.userBareJid);
        let form = JabberDataElement(type: .submit);
        form.addField(HiddenField(name: "FORM_TYPE")).value = "http://jabber.org/protocol/pubsub#publish-options";
        form.addField(TextSingleField(name: "pubsub#access_model", value: "open"));
        form.addField(TextSingleField(name: "pubsub#max_items", value: "1"));
        form.addField(BooleanField(name: "pubsub#persist_items", value: true));
        let options = Element(name: "publish-options", children: [form.submitableElement(type: .submit)]);
        let publish = Element(name: "publish", attributes: ["node": node]);
        publish.addChild(Element(name: "item", attributes: ["id": id]));
        publish.firstChild()?.addChild(payload);
        iq.addChild(Element(name: "pubsub", xmlns: pubsub, children: [publish, options]));
        client.writer.write(iq, completionHandler: { result in completion(result.map { _ in () }.mapError { $0 as Error }) });
    }
    func publishOwn(client: XMPPClient, completion: @escaping (Result<Void, Error>) -> Void) {
        let account = client.userBareJid.stringValue;
        // Fetch first, so publishing this device never silently removes another
        // device's announced key. A missing node is normal on first publication.
        items(client: client, jid: client.userBareJid, node: Self.metadata) { previous in
            self.queue.async {
                var existing: [Element] = [];
                switch previous {
                case .success(let items):
                    guard items.count <= 1 else { completion(.failure(OpenPGPCrypto.Failure("Invalid existing OpenPGP key list"))); return };
                    if let item = items.first {
                        guard let list = item.findChild(name: "public-keys-list", xmlns: Self.namespace) else { completion(.failure(OpenPGPCrypto.Failure("Invalid existing OpenPGP key list"))); return };
                        existing = list.getChildren(name: "pubkey-metadata", xmlns: Self.namespace);
                        let fingerprints = existing.compactMap { $0.getAttribute("v4-fingerprint") };
                        guard fingerprints.count == existing.count, fingerprints.count <= 64,
                              Set(fingerprints.map { $0.uppercased() }).count == fingerprints.count,
                              fingerprints.allSatisfy({ Self.validFingerprint($0) }),
                              existing.allSatisfy({ $0.getAttribute("date").flatMap { Self.metadataDate($0) } != nil }) else {
                            completion(.failure(OpenPGPCrypto.Failure("Invalid existing OpenPGP key list"))); return;
                        };
                    };
                case .failure(let error):
                    guard let xmpp = error as? XMPPError, xmpp.errorCondition == .item_not_found else { completion(.failure(error)); return };
                };
                let own = self.store.localPublicKeys(account: account);
                self.publishOwnKeys(client: client, keys: own, index: 0) { result in
                    do {
                        try result.get();
                        let list = Element(name: "public-keys-list", xmlns: Self.namespace);
                        let local = Set(self.store.fingerprints(account: account));
                        let removed = self.store.removedFingerprints(account: account, jid: account);
                        for item in existing {
                            let fingerprint = item.getAttribute("v4-fingerprint")?.uppercased() ?? "";
                            if !local.contains(fingerprint) && !removed.contains(fingerprint) { list.addChild(item) };
                        };
                        for key in own {
                            list.addChild(Element(name: "pubkey-metadata", attributes: ["v4-fingerprint": key.fingerprint, "date": ISO8601DateFormatter().string(from: Date())]));
                        };
                        self.publish(client: client, node: Self.metadata, payload: list, id: "current") { result in
                            switch result {
                            case .success: self.fetch(client: client, jid: client.userBareJid, completion: completion);
                            case .failure: completion(result);
                            }
                        };
                    } catch { completion(.failure(error)) };
                };
            };
        };
    }
    private func publishOwnKeys(client: XMPPClient, keys: [OpenPGPKeyStore.PublicKey], index: Int, completion: @escaping (Result<Void, Error>) -> Void) {
        guard index < keys.count else { completion(.success(())); return };
        let key = keys[index];
        let payload = Element(name: "pubkey", xmlns: Self.namespace, children: [Element(name: "data", cdata: key.data.base64EncodedString())]);
        publish(client: client, node: Self.metadata + ":" + key.fingerprint, payload: payload, id: ISO8601DateFormatter().string(from: Date())) { result in
            switch result {
            case .success: self.publishOwnKeys(client: client, keys: keys, index: index + 1, completion: completion);
            case .failure: completion(result);
            }
        };
    }
    func encrypt(message: Message, client: XMPPClient, recipients: [BareJID], completion: @escaping (Result<Message, Error>) -> Void) {
        let account = client.userBareJid.stringValue;
        guard store.active(account: account) != nil else { completion(.failure(OpenPGPCrypto.Failure("Create or import an OpenPGP key first."))); return };
        guard let destination = message.to?.bareJid.stringValue, !recipients.isEmpty else { completion(.failure(OpenPGPCrypto.Failure("No OpenPGP recipients"))); return };
        let targets = Array(Set(recipients + [client.userBareJid]));
        guard targets.count <= 256 else { completion(.failure(OpenPGPCrypto.Failure("Too many OpenPGP recipients"))); return };
        var keyBytes = 0;
        func collect(_ index: Int) {
            guard index < targets.count else {
                self.queue.async {
                    do {
                        let keys = try targets.flatMap { try self.store.recipients(account: account, jid: $0.stringValue) };
                        let encoded = try OpenPGPCrypto.execute(.init(operation: "encrypt", account: account, recipient: destination, recipients: targets.map { $0.stringValue },
                            key: self.store.activeSecret(account: account), publicKeys: keys, body: message.body ?? "", url: message.oob,
                            correction: message.lastMessageCorrectionId));
                        guard let data = encoded.data else { throw OpenPGPCrypto.Failure("Empty OpenPGP message") };
                        try OpenPGPArchiveStore.shared.record(message: message, ciphertext: data, account: client.userBareJid, sender: client.userBareJid, timestamp: Date());
                        message.element.removeChildren(where: { !["origin-id", "replace", "reference", "request", "markable"].contains($0.name) });
                        message.body = "This message is encrypted using OpenPGP.";
                        message.addChild(Element(name: "openpgp", cdata: data.base64EncodedString(), xmlns: Self.namespace));
                        message.addChild(Element(name: "encryption", attributes: ["xmlns": "urn:xmpp:eme:0", "namespace": Self.namespace, "name": "OpenPGP (OX)"]));
                        message.hints = [.store];
                        completion(.success(message));
                    } catch { completion(.failure(error)) };
                };
                return;
            };
            self.fetch(client: client, jid: targets[index]) { result in
                switch result {
                case .success:
                    do {
                        keyBytes += try self.store.recipients(account: account, jid: targets[index].stringValue).reduce(0, { $0 + $1.data.count });
                        guard keyBytes <= 8 * 1024 * 1024 else { throw OpenPGPCrypto.Failure("Too much OpenPGP recipient key data") };
                        collect(index + 1);
                    } catch { completion(.failure(error)) };
                case .failure(let error): completion(.failure(error));
                }
            };
        }
        // Publishing also ensures that a peer can verify our signing key.
        publishOwn(client: client) { result in
            switch result {
            case .success: collect(0);
            case .failure(let error): completion(.failure(error));
            }
        };
    }
    func decode(message: Message, account: BareJID, timestamp: Date) throws -> OpenPGPCrypto.Response {
        guard message.getChildren(name: "openpgp", xmlns: Self.namespace).count == 1,
              let text = message.findChild(name: "openpgp", xmlns: Self.namespace)?.value, text.utf8.count < 6 * 1024 * 1024,
              let data = Data(base64Encoded: text.components(separatedBy: .whitespacesAndNewlines).joined()),
              let destination = message.to?.bareJid else { throw OpenPGPCrypto.Failure("Invalid OpenPGP message") };
        var sender = message.from?.bareJid;
        if message.type == .groupchat, let room = message.from?.bareJid {
            sender = message.findChild(name: "x", xmlns: "http://jabber.org/protocol/muc#user")?.findChild(name: "item")?.getAttribute("jid").map { JID($0).bareJid }
                ?? XmppService.instance.getClient(for: account).flatMap { DBChatStore.instance.room(for: $0, with: room)?.occupant(nickname: message.from?.resource ?? "")?.jid?.bareJid };
        };
        guard let identity = sender else { throw OpenPGPCrypto.Failure("The group's real sender JID is unavailable") };
        guard let senderAddress = message.from?.bareJid else { throw OpenPGPCrypto.Failure("Missing OpenPGP sender") };
        let recipient = message.type == .groupchat ? senderAddress : destination;
        try OpenPGPArchiveStore.shared.record(message: message, ciphertext: data, account: account, sender: identity, timestamp: timestamp);
        let known = store.keys(account: account.stringValue, jid: identity.stringValue).filter { $0.trusted };
        if known.isEmpty, let client = XmppService.instance.getClient(for: account) { fetch(client: client, jid: identity) { _ in } };
        return try OpenPGPCrypto.execute(.init(operation: "decrypt", sender: identity.stringValue, recipient: recipient.stringValue,
            secretKeys: store.secrets(account: account.stringValue), publicKeys: known.map { .init(jid: identity.stringValue, data: $0.data) },
            data: data, correction: message.lastMessageCorrectionId, verificationTime: Int64(timestamp.timeIntervalSince1970)));
    }
}
