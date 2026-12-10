import Foundation

/// Transport policy from XEP-0364, independent from the cryptographic implementation.
enum OTRWirePolicy {
    static let namespace = "urn:xmpp:otr:0"
    static let whitespaceBase = " \t  \t\t\t\t \t \t \t  "
    static let whitespaceV2 = "  \t\t  \t "
    static let whitespaceV3 = "  \t\t  \t\t"
    static func isProtocol(_ body: String?) -> Bool {
        guard let body = body else { return false }
        return body.hasPrefix("?OTR:") || body.hasPrefix("?OTRv") || body.hasPrefix("?OTR?") || body.hasPrefix("?OTR,") || body.hasPrefix("?OTR|") || body.hasPrefix("?OTR Error:")
    }
    static func advertisedBody(_ body: String) -> String? {
        guard let range = body.range(of: whitespaceBase) else { return nil }
        var suffix = String(body[range.upperBound...])
        var found = false
        while let version = [whitespaceV2, whitespaceV3].first(where: { suffix.hasPrefix($0) }) {
            suffix.removeFirst(version.count); found = true
        }
        guard found else { return nil }
        return String(body[..<range.lowerBound]) + suffix
    }
    static func fullPeer(_ jid: String, account: String) -> Bool {
        let parts = jid.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[1].isEmpty && parts[0].contains("@") && parts[0] != account
            && !jid.contains(where: { $0 == "\0" || $0 == "\n" || $0 == "\r" })
    }
    static func canProcess(live: Bool, archived: Bool, carbon: Bool, group: Bool, from: String, account: String) -> Bool {
        live && !archived && !carbon && !group && fullPeer(from, account: account)
    }
    static func formattedFingerprint(_ value: String) -> String {
        stride(from: 0, to: value.count, by: 4).map { offset in
            let start = value.index(value.startIndex, offsetBy: offset)
            let end = value.index(start, offsetBy: min(4, value.count - offset))
            return String(value[start..<end]).uppercased()
        }.joined(separator: " ")
    }
}
