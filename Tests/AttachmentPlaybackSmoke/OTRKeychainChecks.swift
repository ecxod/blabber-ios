import Foundation

enum OTRKeychainChecks {
    static func run() throws {
        let prefix = "native-otr-" + UUID().uuidString.lowercased()
        let account = prefix + "@example.invalid"
        let other = prefix + "-other@example.invalid"
        let peer = "peer@example.invalid"
        let defaults = UserDefaults(suiteName: prefix)!
        let store = OTRKeyStore(defaults: defaults)
        defer { try? store.forget(account: account); defaults.removePersistentDomain(forName: prefix) }
        let generated = try OTRCrypto.execute(.init(operation: "identity", account: account))
        guard var bytes = generated.key, let fingerprint = generated.ownFingerprint else { throw OTRCrypto.Failure(message: "Incomplete native OTR identity") }
        defer { bytes.resetBytes(in: bytes.startIndex..<bytes.endIndex) }
        try store.save(identity: bytes, fingerprint: fingerprint, account: account)
        SmokeApp.check(try store.identity(account: account) == bytes, "Native OTR identity did not round-trip through Keychain")
        SmokeApp.check(try store.identity(account: other) == nil, "OTR identity crossed accounts")
        SmokeApp.check(!store.isVerified(fingerprint, account: account, peer: peer), "OTR key generation implicitly trusted a peer")
        store.verify(fingerprint, account: account, peer: peer)
        SmokeApp.check(store.isVerified(fingerprint, account: account, peer: peer), "OTR verification was not retained")
        SmokeApp.check(!store.isVerified(fingerprint, account: other, peer: peer), "OTR verification crossed accounts")
        SmokeApp.check(!store.isVerified(fingerprint, account: account, peer: "other-peer@example.invalid"), "OTR verification crossed peers")
        SmokeApp.check(!store.isVerified(String(repeating: "0", count: 40), account: account, peer: peer), "A changed OTR identity inherited verification")
        var replaced = false
        do { try store.save(identity: Data([1, 2, 3]), fingerprint: "different", account: account); replaced = true } catch { }
        let retained = try store.identity(account: account)
        SmokeApp.check(!replaced && retained == bytes, "OTR identity was replaced implicitly")
    }
}
