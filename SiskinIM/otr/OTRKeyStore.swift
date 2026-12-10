import Foundation
import Security

/// Only public fingerprints/trust are in preferences. Private identities are
/// device-only Keychain data and are never uploaded, logged or put in PEP.
final class OTRKeyStore {
    static let shared = OTRKeyStore()
    private let service = "de.xmpp.blabber.otr.identity"
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
    }
    func identity(account: String) throws -> Data? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw OTRCrypto.Failure(message: "The OTR identity is unavailable. Unlock this iPhone and try again.")
        }
        return data
    }
    func save(identity: Data, fingerprint: String, account: String) throws {
        var item = query(account)
        item[kSecValueData as String] = identity
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        // Never replace an existing identity implicitly.
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
            throw OTRCrypto.Failure(message: "The OTR identity could not be saved.")
        }
        defaults.set(fingerprint, forKey: "blabber.otr.fingerprint." + account)
    }
    func fingerprint(account: String) -> String? { defaults.string(forKey: "blabber.otr.fingerprint." + account) }
    func updateFingerprint(_ fingerprint: String, account: String) { defaults.set(fingerprint, forKey: "blabber.otr.fingerprint." + account) }
    private func trustKey(account: String, peer: String) -> String { "blabber.otr.trust." + account + "\n" + peer }
    func isVerified(_ fingerprint: String, account: String, peer: String) -> Bool {
        (defaults.stringArray(forKey: trustKey(account: account, peer: peer)) ?? []).contains(fingerprint)
    }
    func verify(_ fingerprint: String, account: String, peer: String) {
        var values = Set(defaults.stringArray(forKey: trustKey(account: account, peer: peer)) ?? [])
        values.insert(fingerprint)
        defaults.set(values.sorted(), forKey: trustKey(account: account, peer: peer))
    }
    func forget(account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw OTRCrypto.Failure(message: "The OTR identity could not be removed.")
        }
        for key in defaults.dictionaryRepresentation().keys where key == "blabber.otr.fingerprint." + account || key.hasPrefix("blabber.otr.trust." + account + "\n") {
            defaults.removeObject(forKey: key)
        }
    }
}
