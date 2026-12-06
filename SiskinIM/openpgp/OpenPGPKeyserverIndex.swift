import Foundation

enum OpenPGPKeyserverIndex {
    static func fingerprint(_ value: String) -> Bool {
        value.utf8.count == 40 && value.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
    }
    static func matches(uid: String, address: String) -> Bool {
        let uid = uid.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let address = address.lowercased()
        return uid == address || uid == "xmpp:" + address || uid.hasSuffix("<" + address + ">")
    }
    /// A keyserver index is only a search hint. The actual key's self-certified
    /// UID and its complete fingerprint are checked again after downloading.
    static func fingerprints(_ index: String, address: String) -> [String] {
        var current: String?
        var matches: [String] = []
        for line in index.prefix(256 * 1024).split(separator: "\n") {
            let fields = line.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            if fields.first == "pub" {
                current = fields.count > 1 && fingerprint(fields[1]) ? fields[1].uppercased() : nil
                if fields.count > 6 && (fields[6].contains("r") || fields[6].contains("e")) { current = nil }
            } else if fields.first == "uid", fields.count > 1, let fingerprint = current,
                      let uid = fields[1].removingPercentEncoding, self.matches(uid: uid, address: address),
                      !matches.contains(fingerprint) { matches.append(fingerprint) }
        }
        return Array(matches.prefix(4))
    }
}
