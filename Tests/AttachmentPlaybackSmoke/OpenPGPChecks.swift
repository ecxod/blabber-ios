import Foundation

/// Production Swift/C/Go bridge and Keychain, using local synthetic identities.
enum OpenPGPChecks {
    static func run() throws {
        let prefix = UUID().uuidString.lowercased();
        let alice = prefix + "-alice@xmpp.de";
        let bob = prefix + "-bob@xmpp.de";
        let store = OpenPGPKeyStore.shared;
        let a = try OpenPGPCrypto.execute(.init(operation: "generate", account: alice));
        let b = try OpenPGPCrypto.execute(.init(operation: "generate", account: bob));
        guard let aSecret = a.secretKey, let aPublic = a.publicKey, let bSecret = b.secretKey, let bPublic = b.publicKey, let fingerprint = a.fingerprint else {
            throw OpenPGPCrypto.Failure("Native key generation returned incomplete data");
        };
        try store.addSecret(a, account: alice);
        SmokeApp.check(try store.activeSecret(account: alice) == aSecret, "Private key did not round trip through the isolated Keychain group");
        try store.discover([b], account: alice, jid: bob);
        var unverifiedRejected = false;
        do { _ = try store.recipients(account: alice, jid: bob) } catch { unverifiedRejected = true };
        SmokeApp.check(unverifiedRejected, "Unverified contact key was accepted");
        try store.trust(account: alice, jid: bob, fingerprint: b.fingerprint!, value: true);
        let recipients = try store.recipients(account: alice, jid: bob) + store.recipients(account: alice, jid: alice);
        let encrypted = try OpenPGPCrypto.execute(.init(operation: "encrypt", account: alice, recipient: bob,
            key: store.activeSecret(account: alice), publicKeys: recipients, body: "Native OX: Grüße <>&", url: "aesgcm://xmpp.de/synthetic#fixture", correction: "original"));
        guard let data = encrypted.data else { throw OpenPGPCrypto.Failure("Empty native ciphertext") };
        let opened = try OpenPGPCrypto.execute(.init(operation: "decrypt", sender: alice, recipient: bob,
            secretKeys: [bSecret], publicKeys: [.init(jid: alice, data: aPublic)], data: data, correction: "original"));
        SmokeApp.check(opened.body == "Native OX: Grüße <>&" && opened.fingerprint == fingerprint && opened.url == "aesgcm://xmpp.de/synthetic#fixture", "Authenticated OX payload did not round trip through Swift/C/Go");
        var tampered = data; tampered[tampered.count - 1] ^= 1;
        var rejected = false;
        do { _ = try OpenPGPCrypto.execute(.init(operation: "decrypt", sender: alice, recipient: bob, secretKeys: [bSecret], publicKeys: [.init(jid: alice, data: aPublic)], data: tampered, correction: "original")) } catch { rejected = true };
        SmokeApp.check(rejected, "Tampered native OX ciphertext was accepted");
        // Updating UIDs/subkeys can keep a primary fingerprint unchanged. Keep
        // private versions for archives, but announce that fingerprint only once.
        let variant = try OpenPGPCrypto.execute(.init(operation: "importSecret", account: prefix + "-alias@xmpp.de", key: aSecret, addIdentity: true));
        let imported = try OpenPGPCrypto.execute(.init(operation: "importSecret", account: alice, key: variant.secretKey));
        try store.addSecret(imported, account: alice);
        SmokeApp.check(try store.secrets(account: alice).count == 2, "Updating a key discarded its old private version");
        SmokeApp.check(store.localPublicKeys(account: alice).count == 1, "A primary fingerprint would be announced twice");
        let password = "synthetic native backup password";
        let backup = try OpenPGPCrypto.execute(.init(operation: "backup", account: alice, secretKeys: store.secrets(account: alice), publicKeys: store.trustedPublicKeys(account: alice), password: password));
        let restored = try OpenPGPCrypto.execute(.init(operation: "restore", account: alice, password: password, data: backup.data));
        SmokeApp.check(restored.secretKeys?.count == 2 && restored.publicKeys?.contains(where: { $0.jid == bob }) == true, "Private versions or verified contact keys were lost from the backup");
        let ownCopy = try OpenPGPCrypto.execute(.init(operation: "decrypt", sender: alice, recipient: bob, secretKeys: restored.secretKeys, publicKeys: [.init(jid: alice, data: aPublic)], data: data, correction: "original"));
        SmokeApp.check(ownCopy.body == opened.body, "Restored keys could not decrypt sent history");
        let exported = try OpenPGPCrypto.execute(.init(operation: "exportSecret", key: store.activeSecret(account: alice), password: password));
        let roundTrip = try OpenPGPCrypto.execute(.init(operation: "importSecret", account: alice, key: exported.data, password: password));
        SmokeApp.check(roundTrip.fingerprint == fingerprint, "Standard protected private-key export/import changed its fingerprint");
        _ = bPublic;
    }
}
