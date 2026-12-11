import Foundation

enum LegacyOpenPGPChecks {
    static func run() throws {
        func check(_ value: Bool, _ message: String) throws {
            if !value { throw NSError(domain: "LegacyOpenPGPChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        let alice = try OpenPGPCrypto.execute(.init(operation: "generate", account: "legacy-alice@example.test"))
        let bob = try OpenPGPCrypto.execute(.init(operation: "generate", account: "legacy-bob@example.test"))
        let keys: [OpenPGPCrypto.Key] = [.init(jid: "legacy-alice@example.test", data: alice.publicKey!), .init(jid: "legacy-bob@example.test", data: bob.publicKey!)]
        let sealed = try OpenPGPCrypto.execute(.init(operation: "encryptLegacy", account: "legacy-alice@example.test", recipient: "legacy-bob@example.test", key: alice.secretKey!, publicKeys: keys, body: "Native classic Grüße <>&"))
        let decoded = try OpenPGPCrypto.execute(.init(operation: "decryptLegacy", sender: "legacy-alice@example.test", recipient: "legacy-bob@example.test", secretKeys: [bob.secretKey!], publicKeys: keys, data: sealed.data!))
        try check(decoded.body == "Native classic Grüße <>&" && decoded.signed == true && decoded.fingerprint == alice.fingerprint, "Actual iOS Go bridge preserves classic text, verified signature and fingerprint")
        let file = try OpenPGPCrypto.execute(.init(operation: "decryptLegacyAttachment", sender: "legacy-alice@example.test", recipient: "legacy-bob@example.test", secretKeys: [bob.secretKey!], publicKeys: keys, data: sealed.data!))
        try check(file.data == Data("Native classic Grüße <>&".utf8) && file.body == nil && file.signed == true, "Attachment bytes and signature must cross the actual Swift/C/Go bridge")
        try check(OpenPGPLegacyPayload.isEncryptedAttachment(filename: "foto.JPG.PGP"), "Recognize encrypted JPEG names")
        try check(OpenPGPLegacyPayload.isEncryptedAttachment(filename: "opaque", mimeType: "application/pgp-encrypted; charset=binary"), "Recognize encrypted MIME type")
        try check(!OpenPGPLegacyPayload.isEncryptedAttachment(filename: "foto.jpg", mimeType: "image/jpeg"), "Leave ordinary photos alone")
        try check(OpenPGPLegacyPayload.decryptedFilename("../../foto.jpg.pgp") == "foto.jpg", "Restore safe photo filename")
        try check(OpenPGPLegacyPayload.decryptedFilename("voice.ogg.gpg") == "voice.ogg", "Restore other binary attachment names")
        for ext in ["jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "tiff", "tif", "bmp", "avif", "dng"] {
            let name = "foto." + ext + ".pgp"
            try check(OpenPGPLegacyPayload.isEncryptedAttachment(filename: name), "Recognize encrypted photo: " + name)
            try check(AttachmentMediaKind.detect(mimeType: nil, filename: OpenPGPLegacyPayload.decryptedFilename(name)) == .image, "Decrypted photo must select the image preview: " + name)
        }
        let store = OpenPGPKeyStore.shared
        let ownAccount = "legacy-alice@example.test"
        let otherOwnDevice = try OpenPGPCrypto.execute(.init(operation: "generate", account: ownAccount))
        try store.addSecret(alice, account: ownAccount)
        try store.discover([alice, otherOwnDevice], account: ownAccount, jid: ownAccount)
        let ownCopies = try store.legacyRecipients(account: ownAccount, jid: ownAccount)
        try check(ownCopies.count == 2, "All own published device keys must receive sent classic PGP messages")
        let multi = try OpenPGPCrypto.execute(.init(operation: "encryptLegacy", account: ownAccount, recipient: "legacy-bob@example.test", key: alice.secretKey!, publicKeys: ownCopies + [.init(jid: "legacy-bob@example.test", data: bob.publicKey!)], body: "Sent from first device"))
        for secret in [alice.secretKey!, otherOwnDevice.secretKey!, bob.secretKey!] {
            let copy = try OpenPGPCrypto.execute(.init(operation: "decryptLegacy", sender: ownAccount, recipient: "legacy-bob@example.test", secretKeys: [secret], publicKeys: keys, data: multi.data!))
            try check(copy.body == "Sent from first device", "Recipient or another own device could not decrypt the sent message")
        }
        let local = UUID().uuidString + "@example.test"
        let contact = UUID().uuidString + "@example.test"
        try store.suggest(bob, account: local, jid: contact, legacyOnly: true)
        var rejected = false
        do { _ = try store.legacyRecipients(account: local, jid: contact) } catch { rejected = true }
        try check(rejected, "Public keyserver results must not encrypt until assigned to this contact")
        try store.acceptSuggestion(account: local, jid: contact, fingerprint: bob.fingerprint!)
        try check(try store.legacyRecipients(account: local, jid: contact).count == 1, "Assigned email key must work in classic mode")
        try check(!store.keys(account: local, jid: contact)[0].isVerified, "Assignment must not claim personal fingerprint verification")
        rejected = false
        do { _ = try store.recipients(account: local, jid: contact) } catch { rejected = true }
        try check(rejected, "Email-only keys must never weaken OX's XMPP identity validation")
        try store.remove(account: local, jid: contact, fingerprint: bob.fingerprint!)
        try store.suggest(bob, account: local, jid: contact, legacyOnly: true)
        try check(store.keys(account: local, jid: contact).isEmpty, "Background lookup must not resurrect a deleted key")
        let encoded = sealed.data!.base64EncodedString(options: .lineLength64Characters)
        try check(OpenPGPLegacyPayload.decode(encoded + "\n=AAAA") == sealed.data!, "Accept a peer's optional armor checksum line")
        try check(OpenPGPLegacyPayload.decode("-----BEGIN PGP MESSAGE-----\n" + encoded) == nil, "Reject unexpected armor headers and non-base64 data")
        try check(OpenPGPLegacyPayload.decode("") == nil, "Reject an empty payload")
        try check(OpenPGPLegacyPayload.attachment("aesgcm://upload.example.test/file#abcd") != nil, "Preserve the standard encrypted file URL")
        try check(OpenPGPLegacyPayload.attachment("a https://example.test/ sentence") == nil, "Do not turn arbitrary text into an attachment")
        let signature = try OpenPGPCrypto.execute(.init(operation: "signLegacyPresence", account: "legacy-alice@example.test", key: alice.secretKey!, data: Data("Online".utf8)))
        try check(signature.signed == true && signature.data?.isEmpty == false, "Native legacy presence signature must exist")

        let fingerprint = String(repeating: "A", count: 40)
        let revoked = String(repeating: "B", count: 40)
        let index = "pub:\(fingerprint):1:2048:1::\nuid:Mail%20User%20%3Cmail%40example.test%3E:1::\nuid:xmpp%3Amail%40example.test:1::\npub:\(revoked):1:2048:1::r\nuid:mail%40example.test:1::\npub:1234567890ABCDEF:1:2048:1::\nuid:mail%40example.test:1::"
        try check(OpenPGPKeyserverIndex.fingerprints(index, address: "mail@example.test") == [fingerprint], "Only full fingerprints with matching UID hints, deduplicated and not revoked")
        try check(OpenPGPKeyserverIndex.fingerprints(index, address: "other@example.test").isEmpty, "Do not reuse another contact's index result")
        print("Native classic OpenPGP and keyserver parsing passed; no keyserver or XMPP messages sent")
    }
}
