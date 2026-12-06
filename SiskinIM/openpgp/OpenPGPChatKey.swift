import Foundation

/// Recognizes local key attachments and makes armored blocks tappable. No URLs
/// contain key material; only the selected block is passed to the import screen.
enum OpenPGPChatKey {
    static let maxBytes = 16 * 1024 * 1024
    struct Block {
        let range: NSRange
        let data: Data
    }
    static func blocks(in message: String) -> [Block] {
        guard message.utf8.count <= maxBytes else { return [] }
        let pattern = #"-----BEGIN PGP (PUBLIC|PRIVATE) KEY BLOCK-----[\s\S]*?-----END PGP \1 KEY BLOCK-----"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: message, range: NSRange(message.startIndex..., in: message)).compactMap { match in
            guard let range = Range(match.range, in: message) else { return nil }
            return Block(range: match.range, data: Data(message[range].utf8))
        }
    }
    static func isCandidate(file: URL, mimeType: String? = nil) -> Bool {
        guard file.isFileURL, let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        guard let prefix = try? handle.read(upToCount: 1024) else { return false }
        if let text = String(data: prefix, encoding: .utf8) {
            if text.contains("-----BEGIN PGP PUBLIC KEY BLOCK-----") || text.contains("-----BEGIN PGP PRIVATE KEY BLOCK-----") { return true }
            if text.contains("-----BEGIN PGP ") { return false } // Messages/signatures/backups are not keys.
        }
        guard let byte = prefix.first, byte & 0x80 != 0 else { return mimeType?.lowercased() == "application/pgp-keys" }
        let tag = byte & 0x40 != 0 ? byte & 0x3f : (byte >> 2) & 0x0f
        return tag == 5 || tag == 6
    }
    static func read(file: URL) throws -> Data {
        guard file.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxBytes + 1) ?? Data()
        guard !data.isEmpty, data.count <= maxBytes else { throw CocoaError(.fileReadTooLarge) }
        return data
    }
}
