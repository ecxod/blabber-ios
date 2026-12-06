import Foundation
import Martin
import MartinOMEMO

/// Discover both peer devices and the account's other devices before encoding.
/// The library otherwise only adds already established own-device sessions and
/// may report success even when individual device encryptions have failed.
enum OMEMOMessageEncryption {
    static func encode(message: Message, context: Context, recipients: [BareJID], completionHandler: @escaping (EncryptionResult<Message, SignalError>) -> Void) {
        let module = context.module(.omemo)
        let account = context.userBareJid
        let ownID = DBOMEMOStore.instance.localRegistrationId(forAccount: account).map { Int32(bitPattern: $0) }
        let destinations = Array(Set(recipients + [account])).sorted { $0.stringValue < $1.stringValue }
        var discovered: Set<SignalAddress> = []
        var finished = false
        func finish(_ result: EncryptionResult<Message, SignalError>) {
            guard !finished else { return }
            finished = true
            completionHandler(result)
        }
        // Bound missing library callbacks (notably obsolete own-device bundles).
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { finish(.failure(.noSession)) }
        func discover(_ index: Int) {
            guard !finished else { return }
            guard index < destinations.count else { buildSessions(Array(discovered), index: 0); return }
            let jid = destinations[index]
            // Query PEP afresh, including our own list. A session cache is not
            // a complete device list and can omit another logged-in device.
            context.module(.pubsub).retrieveItems(from: jid, for: OMEMOModule.DEVICES_LIST_NODE, limit: .lastItems(1)) { result in
                DispatchQueue.main.async {
                    guard !finished else { return }
                    let ids: [Int32]
                    switch result {
                    case .failure(let error):
                        if jid == account && error.error.errorCondition == .item_not_found { ids = [] }
                        else { finish(.failure(.noSession)); return }
                    case .success(let response):
                        if response.items.isEmpty { ids = [] }
                        else {
                            guard response.items.count == 1, let list = response.items.first?.payload,
                                  list.name == "list", list.xmlns == "eu.siacs.conversations.axolotl", list.children.count <= 256 else { finish(.failure(.noSession)); return }
                            var parsed: [Int32] = []
                            for device in list.children {
                                guard device.name == "device", let value = device.getAttribute("id"), let id = UInt32(value), id > 0 else { finish(.failure(.noSession)); return }
                                parsed.append(Int32(bitPattern: id))
                            }
                            ids = Array(Set(parsed))
                        }
                    }
                    for identity in DBOMEMOStore.instance.identities(forAccount: account, andName: jid.stringValue) {
                        _ = DBOMEMOStore.instance.setStatus(active: ids.contains(identity.address.deviceId), forIdentity: identity.address, andAccount: account)
                    }
                    discovered.formUnion(ids.filter { !(jid == account && $0 == ownID) }.map { SignalAddress(name: jid.stringValue, deviceId: $0) })
                    discover(index + 1)
                }
            }
        }
        func buildSessions(_ addresses: [SignalAddress], index: Int) {
            guard !finished else { return }
            guard index < addresses.count else { encrypt(); return }
            let address = addresses[index]
            if DBOMEMOStore.instance.containsSessionRecord(forAccount: account, andAddress: address) {
                buildSessions(addresses, index: index + 1)
            } else {
                module.buildSession(forAddress: address) {
                    DispatchQueue.main.async { buildSessions(addresses, index: index + 1) }
                }
            }
        }
        func encrypt() {
            var accepted: [SignalAddress] = []
            for address in discovered {
                let identities = DBOMEMOStore.instance.identities(forAccount: account, andName: address.name).filter { $0.address.deviceId == address.deviceId }
                let active = identities.filter { $0.status.isActive }
                let trusted = active.contains { OMEMOTrustPolicy.accepts(status: $0.status.rawValue) }
                if trusted {
                    guard DBOMEMOStore.instance.containsSessionRecord(forAccount: account, andAddress: address) else { finish(.failure(.noSession)); return }
                    accepted.append(address)
                } else if active.isEmpty && OMEMOTrustPolicy.blindTrust {
                    // A published device whose bundle could not be established
                    // must not silently disappear from the encrypted envelope.
                    finish(.failure(.noSession)); return
                }
            }
            for peer in Set(recipients) where peer != account {
                guard accepted.contains(where: { $0.name == peer.stringValue }) else { finish(.failure(.noSession)); return }
            }
            guard !accepted.isEmpty else { finish(.failure(.noSession)); return }
            // The encoder also includes active trusted own sessions. Check the
            // resulting header against every address selected above.
            module.encode(message: message, forAddresses: accepted) { result in
                if case .successMessage(let encoded, _) = result {
                    let keys = encoded.findChild(name: "encrypted", xmlns: "eu.siacs.conversations.axolotl")?.findChild(name: "header")?.getChildren(name: "key") ?? []
                    let encodedIDs = keys.compactMap { key -> Int32? in
                        guard let value = key.getAttribute("rid") else { return nil }
                        return Int32(value) ?? UInt32(value).map { Int32(bitPattern: $0) }
                    }
                    guard OMEMOTrustPolicy.covers(required: accepted.map { $0.deviceId }, available: encodedIDs) else { finish(.failure(.noSession)); return }
                }
                finish(result)
            }
        }
        DispatchQueue.main.async { discover(0) }
    }
}
