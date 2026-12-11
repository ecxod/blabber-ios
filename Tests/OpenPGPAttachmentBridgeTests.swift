import Foundation

@main
struct OpenPGPAttachmentBridgeTests {
    static func main() throws {
        let sender = "attachment-sender@example.test"
        let recipient = "attachment-recipient@example.test"
        let alice = try OpenPGPCrypto.execute(.init(operation: "generate", account: sender))
        let bob = try OpenPGPCrypto.execute(.init(operation: "generate", account: recipient))
        let keys: [OpenPGPCrypto.Key] = [.init(jid: sender, data: alice.publicKey!), .init(jid: recipient, data: bob.publicKey!)]
        let text = "Attachment bytes: Grüße <>&\u{0}"
        let sealed = try OpenPGPCrypto.execute(.init(operation: "encryptLegacy", account: sender, recipient: recipient, key: alice.secretKey!, publicKeys: keys, body: text))
        let result = try OpenPGPCrypto.execute(.init(operation: "decryptLegacyAttachment", sender: sender, recipient: recipient, secretKeys: [bob.secretKey!], publicKeys: keys, data: sealed.data!))
        precondition(result.data == Data(text.utf8) && result.body == nil && result.signed == true && result.fingerprint == alice.fingerprint, "Swift/C/Go bridge changed the attachment bytes or signature")
        // Classic senders also encrypt a copy to their own key. Use a third,
        // unrelated account to verify rejection, rather than the sender's key.
        let unrelated = try OpenPGPCrypto.execute(.init(operation: "generate", account: "unrelated@example.test"))
        var rejected = false
        do {
            _ = try OpenPGPCrypto.execute(.init(operation: "decryptLegacyAttachment", sender: sender, recipient: recipient, secretKeys: [unrelated.secretKey!], publicKeys: keys, data: sealed.data!))
        } catch { rejected = true }
        precondition(rejected, "Attachment decrypted with another account's private key")
        for ext in ["jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "tiff", "tif", "bmp", "avif", "dng"] {
            for suffix in ["pgp", "PGP", "gpg"] {
                let filename = "photo." + ext + "." + suffix
                precondition(OpenPGPLegacyPayload.isEncryptedAttachment(filename: filename))
                let restored = OpenPGPLegacyPayload.decryptedFilename(filename)
                precondition(restored == "photo." + ext)
                precondition(AttachmentMediaKind.detect(mimeType: nil, filename: restored) == .image, "Decrypted file did not select the photo preview")
            }
        }
        precondition(OpenPGPLegacyPayload.isEncryptedAttachment(filename: "opaque", mimeType: "application/pgp-encrypted; charset=binary"))
        precondition(!OpenPGPLegacyPayload.isEncryptedAttachment(filename: "photo.jpg", mimeType: "image/jpeg"))
        precondition(OpenPGPLegacyPayload.decryptedFilename("../../photo.png.pgp") == "photo.png")
        precondition(OpenPGPLegacyPayload.decryptedFilename("audio.ogg.gpg") == "audio.ogg")
        print("OpenPGP attachment bridge, account isolation and all image filename checks passed")
    }
}
