import Foundation

/// XEP-0027 transports ASCII armor without its header/footer. Some peers retain
/// the optional CRC24 line; it is not part of the encrypted OpenPGP packet.
enum OpenPGPLegacyPayload {
    static let maxAttachmentCiphertext = 20 * 1024 * 1024

    static func isEncryptedAttachment(filename: String?, mimeType: String? = nil) -> Bool {
        let ext = (filename.map { URL(fileURLWithPath: $0).pathExtension } ?? "").lowercased()
        let mime = (mimeType ?? "").split(separator: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["pgp", "gpg"].contains(ext) || mime == "application/pgp-encrypted"
    }

    static func decryptedFilename(_ filename: String) -> String {
        var name = URL(fileURLWithPath: filename).lastPathComponent
        if ["pgp", "gpg"].contains(URL(fileURLWithPath: name).pathExtension.lowercased()) {
            name = (name as NSString).deletingPathExtension
        }
        return name.isEmpty || name == "." || name == ".." ? "attachment" : name
    }

    static func decode(_ text: String) -> Data? {
        guard text.utf8.count <= 6 * 1024 * 1024 else { return nil }
        var lines = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        if let last = lines.last, last.hasPrefix("="), last.count == 5 { lines.removeLast() }
        let value = lines.joined()
        guard !value.isEmpty, let data = Data(base64Encoded: value), data.count <= 4 * 1024 * 1024 else { return nil }
        return data
    }
    static func attachment(_ body: String) -> String? {
        guard !body.contains(where: { $0.isWhitespace }), let url = URLComponents(string: body),
              ["https", "aesgcm"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return body
    }
}
