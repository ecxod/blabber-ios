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
        let publicCollection = try OpenPGPCrypto.execute(.init(operation: "exportPublicBundle", publicKeys: [.init(jid: alice, data: aPublic), .init(jid: bob, data: bPublic)]))
        let collection = try OpenPGPCrypto.execute(.init(operation: "readKeyBundle", key: publicCollection.data))
        SmokeApp.check(collection.transferKeys?.map { $0.fingerprint } == [a.fingerprint!, b.fingerprint!], "Native bridge lost a key or changed its fingerprint")
        SmokeApp.check(collection.transferKeys?.allSatisfy { !$0.isPrivate && !$0.identities.isEmpty } == true, "Public collection preview lost its identity/type")
        SmokeApp.check(store.keys(account: alice, jid: bob).isEmpty, "Preview assigned a contact key without confirmation")
        let chosen = try OpenPGPCrypto.execute(.init(operation: "inspect", account: bob, key: collection.transferKeys![1].data))
        let collectionAccount = prefix + "-collection@xmpp.de"
        try store.importPublic(chosen, account: collectionAccount, jid: bob)
        SmokeApp.check(store.keys(account: collectionAccount, jid: bob).count == 1 && store.keys(account: alice, jid: bob).isEmpty && store.active(account: alice) == a.fingerprint, "Public import crossed accounts or changed the own active private key")
        SmokeApp.check(try store.activeSecret(account: alice) == aSecret, "Private key did not round trip through the isolated Keychain group");
        try store.discover([b], account: alice, jid: bob);
        SmokeApp.check(try store.recipients(account: alice, jid: bob).count == 1, "A published contact key required manual fingerprint approval");
        SmokeApp.check(!store.keys(account: alice, jid: bob)[0].isVerified, "Automatic acceptance claimed a personal comparison");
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
        SmokeApp.check(restored.publicKeys?.first(where: { $0.jid == bob })?.verified == false, "Backup promoted automatic acceptance to personal verification");
        SmokeApp.check(restored.publicKeys?.first(where: { $0.jid == bob })?.manuallyImported == false, "Backup turned a discovered historic key into a manually pinned key");
        SmokeApp.check(restored.publicKeys?.first(where: { $0.jid == alice })?.verified == true, "Backup lost the existing own-key confirmation");
        let ownCopy = try OpenPGPCrypto.execute(.init(operation: "decrypt", sender: alice, recipient: bob, secretKeys: restored.secretKeys, publicKeys: [.init(jid: alice, data: aPublic)], data: data, correction: "original"));
        SmokeApp.check(ownCopy.body == opened.body, "Restored keys could not decrypt sent history");
        let exported = try OpenPGPCrypto.execute(.init(operation: "exportSecret", key: store.activeSecret(account: alice), password: password));
        let roundTrip = try OpenPGPCrypto.execute(.init(operation: "importSecret", account: alice, key: exported.data, password: password));
        SmokeApp.check(roundTrip.fingerprint == fingerprint, "Standard protected private-key export/import changed its fingerprint");
        try deletionAndPublicImport(store: store, account: alice, original: imported, contact: bob, contactKey: b);
        try automaticDiscovery(store: store, account: prefix + "-policy@xmpp.de");
        try explicitSelection(store: store, account: prefix + "-selection@xmpp.de");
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
        try store.setVerification(account: account, jid: contact, fingerprint: other.fingerprint!, value: true);
        try store.remove(account: account, jid: contact, fingerprint: contactKey.fingerprint!);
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
        SmokeApp.check(!store.keys(account: account, jid: contact).first(where: { $0.fingerprint == contactKey.fingerprint })!.isVerified, "Reimport restored deleted personal verification");
        SmokeApp.check(!store.fingerprints(account: account).contains(contactKey.fingerprint!), "Public import created a private Keychain entry");
        let unexpectedSecret = try? store.secret(account: account, fingerprint: contactKey.fingerprint!);
        SmokeApp.check(unexpectedSecret == nil, "Public import stored private material");
        try store.discover([contactKey, other], account: account, jid: contact);
        try store.setVerification(account: account, jid: contact, fingerprint: contactKey.fingerprint!, value: true);
        SmokeApp.check(try store.recipients(account: account, jid: contact).count == 2, "Verified public reimport did not restore the full recipient set");
        // The same public key belonging to another local account is untouched.
        try store.importPublic(publicKey, account: contact, jid: contact);
        try store.remove(account: account, jid: contact, fingerprint: contactKey.fingerprint!);
        SmokeApp.check(store.keys(account: contact, jid: contact).count == 1, "Deletion crossed an account boundary");
        try store.importPublic(retired, account: account, jid: account);
        SmokeApp.check(!store.removedFingerprints(account: account, jid: account).contains(retiredFingerprint), "Explicit own public reimport did not undo deletion");
    }
    private static func explicitSelection(store: OpenPGPKeyStore, account: String) throws {
        let contact = account + ".contact"
        let wrong = try OpenPGPCrypto.execute(.init(operation: "generate", account: contact))
        let correct = try OpenPGPCrypto.execute(.init(operation: "generate", account: contact))
        try store.discover([wrong], account: account, jid: contact)
        try store.remove(account: account, jid: contact, fingerprint: wrong.fingerprint!)
        try store.remove(account: account, jid: contact, fingerprint: wrong.fingerprint!)
        try store.importPublic(correct, account: account, jid: contact)
        do {
            _ = try store.recipients(account: account, jid: contact)
            throw OpenPGPCrypto.Failure("Deleted publication did not require a deliberate choice")
        } catch let conflict as OpenPGPKeyStore.PublishedKeyConflict {
            SmokeApp.check(conflict.deleted == [wrong.fingerprint!] && conflict.imported == [correct.fingerprint!], "Conflict omitted exact fingerprints")
        }
        try store.chooseRecipients(account: account, jid: contact, format: .ox, fingerprints: [correct.fingerprint!])
        try store.discover([wrong], account: account, jid: contact)
        SmokeApp.check(try store.recipients(account: account, jid: contact).map { $0.data } == [correct.publicKey!], "A stale publication overrode the user's explicit key choice")
        var blockedClassic = false
        do { _ = try store.legacyRecipients(account: account, jid: contact) } catch is OpenPGPKeyStore.PublishedKeyConflict { blockedClassic = true }
        SmokeApp.check(blockedClassic, "OX choice unexpectedly changed classic PGP")
        try store.chooseRecipients(account: account, jid: contact, format: .classic, fingerprints: [correct.fingerprint!])
        SmokeApp.check(try store.legacyRecipients(account: account, jid: contact).map { $0.data } == [correct.publicKey!], "Classic PGP ignored the explicitly chosen key")
        try store.restorePublished(account: account, jid: contact, fingerprints: [wrong.fingerprint!], format: .ox)
        SmokeApp.check(store.keys(account: account, jid: contact).contains { $0.fingerprint == wrong.fingerprint && !$0.isVerified }, "Public undelete lost cached material or restored personal verification")
        SmokeApp.check(store.explicitSelection(account: account, jid: contact, format: .ox).isEmpty, "Undelete did not return this format to automatic selection")
        try store.remove(account: account, jid: contact, fingerprint: correct.fingerprint!)
        var blockedMissingSelection = false
        do { _ = try store.legacyRecipients(account: account, jid: contact) } catch { blockedMissingSelection = true }
        SmokeApp.check(blockedMissingSelection, "Deleting a selected key silently used a different key")
    }
    private static func automaticDiscovery(store: OpenPGPKeyStore, account: String) throws {
        let contact = account + ".contact";
        let a = try OpenPGPCrypto.execute(.init(operation: "generate", account: account));
        let anotherOwnDevice = try OpenPGPCrypto.execute(.init(operation: "generate", account: account));
        let first = try OpenPGPCrypto.execute(.init(operation: "generate", account: contact));
        let replacement = try OpenPGPCrypto.execute(.init(operation: "generate", account: contact));
        try store.discover([a, anotherOwnDevice], account: account, jid: account);
        SmokeApp.check(try store.recipients(account: account, jid: account).count == 2, "Another own device required manual approval");
        try store.discover([first], account: account, jid: contact);
        try store.setVerification(account: account, jid: contact, fingerprint: first.fingerprint!, value: true);
        try store.discover([first, replacement], account: account, jid: contact);
        SmokeApp.check(try store.recipients(account: account, jid: contact).count == 2, "A new contact device required manual approval");
        try store.discover([replacement], account: account, jid: contact);
        let current = try store.recipients(account: account, jid: contact);
        SmokeApp.check(current.count == 1, "A published key change required manual approval");
        SmokeApp.check(!store.keys(account: account, jid: contact).first(where: { $0.fingerprint == replacement.fingerprint })!.isVerified, "Verification carried over to a different fingerprint");
        SmokeApp.check(store.keys(account: account, jid: contact).first(where: { $0.fingerprint == first.fingerprint })!.isVerified, "An archived key lost its personal verification");
        try store.setVerification(account: account, jid: contact, fingerprint: replacement.fingerprint!, value: true);
        try store.setVerification(account: account, jid: contact, fingerprint: replacement.fingerprint!, value: false);
        SmokeApp.check(try store.recipients(account: account, jid: contact).count == 1, "Removing an optional comparison blocked encryption");
        let ownKeys = try store.recipients(account: account, jid: account);
        let allKeys = current + ownKeys;
        let encrypted = try OpenPGPCrypto.execute(.init(operation: "encrypt", account: account, recipient: "fixture@conference.xmpp.de", recipients: [contact], key: a.secretKey, publicKeys: allKeys, body: "Automatic group keys"));
        let decrypted = try OpenPGPCrypto.execute(.init(operation: "decrypt", sender: account, recipient: "fixture@conference.xmpp.de", secretKeys: [replacement.secretKey!], publicKeys: [.init(jid: account, data: a.publicKey!)], data: encrypted.data));
        SmokeApp.check(decrypted.body == "Automatic group keys", "Group encryption failed with automatically accepted keys");
        let legacy = OpenPGPKeyStore.PublicKey(account: account, jid: contact, fingerprint: first.fingerprint!, data: first.publicKey!, trusted: true, advertised: false, canEncrypt: true);
        let restored = try JSONDecoder().decode(OpenPGPKeyStore.PublicKey.self, from: JSONEncoder().encode(legacy));
        SmokeApp.check(restored.isVerified, "Legacy confirmed keys lost their verification during migration");
        // An authoritative missing publication permits the composer fallback;
        // invalid or deliberately excluded keys must not be classified missing.
        try store.discover([], account: account, jid: contact);
        var missing = false;
        do { _ = try store.recipients(account: account, jid: contact) } catch is OpenPGPKeyStore.MissingPublicKey { missing = true };
        SmokeApp.check(missing, "Missing PEP publication was not distinguished from another error");
        let publicKey = try OpenPGPCrypto.execute(.init(operation: "inspect", account: contact, key: replacement.publicKey));
        try store.importPublic(publicKey, account: account, jid: contact);
        try store.discover([], account: account, jid: contact);
        SmokeApp.check(try store.recipients(account: account, jid: contact).count == 1, "A manually imported key could not be used without PEP");
        var unusable = publicKey; unusable.canEncrypt = false;
        try store.importPublic(unusable, account: account, jid: contact);
        missing = false; var rejected = false;
        do { _ = try store.recipients(account: account, jid: contact) } catch is OpenPGPKeyStore.MissingPublicKey { missing = true } catch { rejected = true };
        SmokeApp.check(rejected && !missing, "An unusable existing key incorrectly allowed a plaintext fallback");
        try store.addSecret(a, account: account);
        try store.discover([], account: account, jid: account);
        SmokeApp.check(try store.recipients(account: account, jid: account).count == 1, "A local own key required PEP publication for encrypted self notes");
    }
}
