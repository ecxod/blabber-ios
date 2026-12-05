import Foundation
import CryptoKit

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
        try deletionAndPublicImport(store: store, account: alice, original: imported, contact: bob, contactKey: b);
        _ = bPublic;
    }
    private static func deletionAndPublicImport(store: OpenPGPKeyStore, account: String, original: OpenPGPCrypto.Response, contact: String, contactKey: OpenPGPCrypto.Response) throws {
        let fingerprint = original.fingerprint!;
        let before = try store.activeSecret(account: account);
        var rejected = false;
        do { try store.remove(account: account, jid: account, fingerprint: fingerprint, includingPrivateKey: true) } catch { rejected = true };
        let afterRejectedDeletion = try store.activeSecret(account: account);
        SmokeApp.check(rejected && afterRejectedDeletion == before, "Active private key deletion was not blocked");
        let retired = try OpenPGPCrypto.execute(.init(operation: "generate", account: account));
        let updated = try OpenPGPCrypto.execute(.init(operation: "importSecret", account: account + ".alias", key: retired.secretKey, addIdentity: true));
        try store.addSecret(retired, account: account, activate: false);
        try store.addSecret(updated, account: account, activate: false);
        let retiredFingerprint = retired.fingerprint!;
        let retained = try store.secrets(account: account).count;
        rejected = false;
        do { try store.remove(account: account, jid: account, fingerprint: retiredFingerprint) } catch { rejected = true };
        SmokeApp.check(rejected, "Private key deletion bypassed explicit confirmation");
        try store.remove(account: account, jid: account, fingerprint: retiredFingerprint, includingPrivateKey: true);
        SmokeApp.check(try store.secrets(account: account).count == retained - 2, "Deletion left historic private subkey versions behind");
        let historic = retiredFingerprint + "@" + SHA256.hash(data: retired.secretKey!).map { String(format: "%02x", $0) }.joined();
        for version in [retiredFingerprint, historic] {
            let leftover = try? store.secret(account: account, fingerprint: version);
            SmokeApp.check(leftover == nil, "Deleted private material remains readable in Keychain");
        };
        let afterOtherDeletion = try store.activeSecret(account: account);
        SmokeApp.check(store.active(account: account) == fingerprint && afterOtherDeletion == before, "Deleting another key changed the active private key");
        try store.discover([original, retired], account: account, jid: account);
        SmokeApp.check(!store.keys(account: account, jid: account).contains(where: { $0.fingerprint == retiredFingerprint }), "Deleted own key returned after discovery");
        SmokeApp.check(store.removedFingerprints(account: account, jid: account).contains(retiredFingerprint), "Deleted key could be published again by this device");
        // Deleting one of two advertised contact keys must not silently encrypt
        // to an incomplete device set, nor restore its former trust on reimport.
        let other = try OpenPGPCrypto.execute(.init(operation: "generate", account: contact));
        try store.discover([contactKey, other], account: account, jid: contact);
        try store.trust(account: account, jid: contact, fingerprint: other.fingerprint!, value: true);
        try store.remove(account: account, jid: contact, fingerprint: contactKey.fingerprint!);
        rejected = false;
        do { _ = try store.recipients(account: account, jid: contact) } catch { rejected = true };
        SmokeApp.check(rejected, "Deleting a known advertised contact key did not block sending immediately");
        try store.discover([contactKey, other], account: account, jid: contact);
        rejected = false;
        do { _ = try store.recipients(account: account, jid: contact) } catch { rejected = true };
        SmokeApp.check(rejected && store.keys(account: account, jid: contact).count == 1, "Deleted advertised contact key was silently ignored or redisplayed");
        let publicKey = try OpenPGPCrypto.execute(.init(operation: "inspect", account: contact, key: contactKey.publicKey));
        try store.importPublic(publicKey, account: account, jid: contact);
        SmokeApp.check(!store.keys(account: account, jid: contact).first(where: { $0.fingerprint == contactKey.fingerprint })!.trusted, "Reimport restored deleted trust automatically");
        SmokeApp.check(!store.fingerprints(account: account).contains(contactKey.fingerprint!), "Public import created a private Keychain entry");
        let unexpectedSecret = try? store.secret(account: account, fingerprint: contactKey.fingerprint!);
        SmokeApp.check(unexpectedSecret == nil, "Public import stored private material");
        try store.discover([contactKey, other], account: account, jid: contact);
        try store.trust(account: account, jid: contact, fingerprint: contactKey.fingerprint!, value: true);
        SmokeApp.check(try store.recipients(account: account, jid: contact).count == 2, "Verified public reimport did not restore the full recipient set");
        // The same public key belonging to another local account is untouched.
        try store.importPublic(publicKey, account: contact, jid: contact);
        try store.remove(account: account, jid: contact, fingerprint: contactKey.fingerprint!);
        SmokeApp.check(store.keys(account: contact, jid: contact).count == 1, "Deletion crossed an account boundary");
        try store.importPublic(retired, account: account, jid: account);
        SmokeApp.check(!store.removedFingerprints(account: account, jid: account).contains(retiredFingerprint), "Explicit own public reimport did not undo deletion");
    }
}
