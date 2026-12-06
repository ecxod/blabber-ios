import Foundation

/// Recognizes local key attachments and makes armored blocks tappable. No URLs
/// contain key material; only the selected block is passed to the import screen.
enum OpenPGPChatKey {
    static let fileExtensions: Set<String> = ["txt", "asc", "pgp", "gpg", "key", "pem"]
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
        let limit = fileExtensions.contains(file.pathExtension.lowercased()) ? maxBytes + 1 : 1024
        guard let prefix = try? readPrefix(file: file, limit: limit), prefix.count <= maxBytes else { return false }
        if let text = String(data: prefix, encoding: .utf8) ?? String(data: prefix, encoding: .utf16) {
            if text.contains("-----BEGIN PGP PUBLIC KEY BLOCK-----") || text.contains("-----BEGIN PGP PRIVATE KEY BLOCK-----") { return true }
            if text.contains("-----BEGIN PGP ") { return false } // Messages/signatures/backups are not keys.
        }
        guard let byte = prefix.first, byte & 0x80 != 0 else { return mimeType?.lowercased() == "application/pgp-keys" }
        let tag = byte & 0x40 != 0 ? byte & 0x3f : (byte >> 2) & 0x0f
        return tag == 5 || tag == 6
    }
    static func read(file: URL) throws -> Data {
        let data = try readPrefix(file: file, limit: maxBytes + 1)
        guard !data.isEmpty, data.count <= maxBytes else { throw CocoaError(.fileReadTooLarge) }
        if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
            let keys = blocks(in: text)
            if !keys.isEmpty {
                guard text.components(separatedBy: "-----BEGIN PGP ").count - 1 == keys.count else { throw CocoaError(.fileReadCorruptFile) }
                var result = Data()
                for key in keys { if !result.isEmpty { result.append(10) }; result.append(key.data) }
                return result
            }
        }
        return data
    }

    /// InputStream supports the complete iOS 13 target, propagates read errors
    /// and never reads an unbounded file into memory.
    private static func readPrefix(file: URL, limit: Int) throws -> Data {
        guard file.isFileURL, let stream = InputStream(url: file) else { throw CocoaError(.fileReadUnsupportedScheme) }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: min(limit, 65536))
        while data.count < limit {
            let count = stream.read(&buffer, maxLength: min(buffer.count, limit - data.count))
            if count < 0 { throw stream.streamError ?? CocoaError(.fileReadUnknown) }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }
}
