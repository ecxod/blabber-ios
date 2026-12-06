import Foundation

enum ChatKeyImportChecks {
    static func run() throws {
        func check(_ condition: Bool, _ message: String) throws {
            if !condition { throw NSError(domain: "ChatKeyImportChecks", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        let publicKey = "-----BEGIN PGP PUBLIC KEY BLOCK-----\nYWJj\n-----END PGP PUBLIC KEY BLOCK-----"
        let privateKey = publicKey.replacingOccurrences(of: "PUBLIC", with: "PRIVATE")
        let message = "🇷🇴 Grüße: \(publicKey)\n\n\(privateKey)"
        let blocks = OpenPGPChatKey.blocks(in: message)
        try check(blocks.count == 2, "Both inline keys must be independently selectable")
        try check(blocks.map { String(data: $0.data, encoding: .utf8)! } == [publicKey, privateKey], "Unicode prefixes must not corrupt selected key bytes")
        for block in blocks {
            try check((message as NSString).substring(with: block.range) == String(data: block.data, encoding: .utf8), "Link range must match selected key")
        }
        try check(OpenPGPChatKey.blocks(in: publicKey.replacingOccurrences(of: "END PGP PUBLIC", with: "END PGP PRIVATE")).isEmpty, "Mismatched armor must not be a key link")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".asc")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(publicKey.utf8).write(to: file)
        try check(OpenPGPChatKey.isCandidate(file: file), "Recognize armored attachment")
        try check(try OpenPGPChatKey.read(file: file) == Data(publicKey.utf8), "Read exact local bytes")
        for ext in ["txt", "asc", "pgp", "gpg", "key", "pem"] {
            let attachment = file.deletingPathExtension().appendingPathExtension(ext)
            defer { try? FileManager.default.removeItem(at: attachment) }
            for encoding in [String.Encoding.utf8, .utf16] {
                try (String(repeating: "comment ", count: 300) + "\n" + publicKey).data(using: encoding)!.write(to: attachment)
                try check(OpenPGPChatKey.isCandidate(file: attachment), "Find keys after comments in all four extensions and encodings")
                try check(try OpenPGPChatKey.read(file: attachment) == Data(publicKey.utf8), "Extract only selected armored key")
            }
            try Data("ordinary text".utf8).write(to: attachment)
            try check(!OpenPGPChatKey.isCandidate(file: attachment), "Do not hijack normal text attachments")
        }
        let collection = Data((publicKey + "\n" + publicKey).utf8)
        try collection.write(to: file)
        try check(try OpenPGPChatKey.read(file: file) == collection, "A collection must retain every armored block")
        try Data((publicKey + "\n-----BEGIN PGP PUBLIC KEY BLOCK-----\ntruncated").utf8).write(to: file)
        do { _ = try OpenPGPChatKey.read(file: file); throw NSError(domain: "ChatKeyImportChecks", code: 3) }
        catch let error as CocoaError { try check(error.code == .fileReadCorruptFile, "Do not silently discard a truncated second key") }
        let certificate = "-----BEGIN CERTIFICATE-----\nYWJj\n-----END CERTIFICATE-----"
        try Data(certificate.utf8).write(to: file)
        try check(!OpenPGPChatKey.isCandidate(file: file), "X.509 certificates are not OpenPGP keys")
        let binaryPrefixes: [[UInt8]] = [[0xc6, 0x01, 0x04], [0x94, 0x01, 0x04]]
        for bytes in binaryPrefixes {
            try Data(bytes).write(to: file)
            try check(OpenPGPChatKey.isCandidate(file: file), "Recognize binary public/secret key packets")
        }
        let encrypted = publicKey.replacingOccurrences(of: "PUBLIC KEY BLOCK", with: "MESSAGE")
        try Data(encrypted.utf8).write(to: file)
        try check(!OpenPGPChatKey.isCandidate(file: file, mimeType: "application/pgp-keys"), "An encrypted message is not a key even with a false MIME label")
        try Data("ordinary text".utf8).write(to: file)
        try check(!OpenPGPChatKey.isCandidate(file: file), "A filename suffix alone must not trigger an import")
        try Data(repeating: 0x41, count: OpenPGPChatKey.maxBytes + 1).write(to: file)
        do { _ = try OpenPGPChatKey.read(file: file); throw NSError(domain: "ChatKeyImportChecks", code: 2) }
        catch let error as CocoaError { try check(error.code == .fileReadTooLarge, "Oversize read must be bounded") }
        print("Chat key imports: Unicode ranges, separate blocks, binary keys, messages and size limit PASS")
    }
}
