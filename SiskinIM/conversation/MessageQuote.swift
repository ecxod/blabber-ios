import Foundation

/// Text fallbacks remain readable by other clients. Media links reference a
/// message, never an attachment download URL or an encrypted attachment's key.
enum MessageQuote {
    struct MediaReference: Equatable {
        let peer: String
        let id: String
        let sender: String
        let kind: String
        var uri: String {
            func escape(_ value: String) -> String {
                value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            }
            return "xmpp:\(escape(peer))?message;id=\(escape(id));sender=\(escape(sender));media=\(kind)"
        }
        init(peer: String, id: String, sender: String, kind: String) {
            self.peer = peer; self.id = id; self.sender = sender; self.kind = kind
        }
        init?(uri: String) {
            guard uri.count < 8192, let components = URLComponents(string: uri),
                  components.scheme == "xmpp", components.host == nil, components.fragment == nil,
                  !components.path.isEmpty, let query = components.percentEncodedQuery else { return nil }
            let fields = query.components(separatedBy: ";")
            guard fields.first == "message" else { return nil }
            var values: [String: String] = [:]
            for field in fields.dropFirst() {
                let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard pair.count == 2, let value = String(pair[1]).removingPercentEncoding,
                      values[String(pair[0])] == nil else { return nil }
                values[String(pair[0])] = value
            }
            guard let id = values["id"], !id.isEmpty, let sender = values["sender"], !sender.isEmpty,
                  let kind = values["media"], ["image", "audio", "video"].contains(kind) else { return nil }
            self.init(peer: components.path, id: id, sender: sender, kind: kind)
        }
    }
    struct MediaQuote {
        let reference: MediaReference
        let label: String
    }
    static func selectedText(in text: String, range: NSRange) -> String? {
        let units = text.utf16
        guard range.location != NSNotFound, range.location >= 0, range.length > 0,
              range.location <= units.count, range.length <= units.count - range.location else { return nil }
        let start = units.index(units.startIndex, offsetBy: range.location)
        let end = units.index(start, offsetBy: range.length)
        let selected = units[start..<end]
        let value = String(decoding: selected, as: UTF16.self)
        // Reject half a surrogate pair instead of quoting a replacement glyph.
        guard value.utf16.elementsEqual(selected) else { return nil }
        return value
    }
    static func format(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.hasPrefix(">") ? ">" + $0 : "> " + $0 }.joined(separator: "\n")
    }
    static func append(_ quote: String, to draft: String?) -> String {
        guard let draft = draft, !draft.isEmpty else { return format(quote) + "\n" }
        return draft + (draft.hasSuffix("\n") ? "" : "\n") + format(quote) + "\n"
    }
    private static func unquote(_ line: String) -> String? {
        guard line.hasPrefix(">") else { return nil }
        return String(line.drop(while: { $0 == ">" || $0 == " " })).trimmingCharacters(in: .whitespaces)
    }
    static func media(in text: String) -> [MediaQuote] {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated().compactMap { index, line in
            guard let value = unquote(line), let reference = MediaReference(uri: value) else { return nil }
            let previous = index > 0 ? unquote(lines[index - 1]) : nil
            let label = previous.flatMap { isMediaLabel($0) ? $0 : nil } ?? reference.kind
            return MediaQuote(reference: reference, label: label)
        }
    }
    static func mediaBlocks(in text: String) -> [(range: NSRange, quote: MediaQuote)] {
        let lines = text.components(separatedBy: "\n")
        var offsets: [Int] = []
        var offset = 0
        for line in lines { offsets.append(offset); offset += (line as NSString).length + 1 }
        return lines.enumerated().compactMap { index, line in
            guard let value = unquote(line), let reference = MediaReference(uri: value) else { return nil }
            var start = index
            var label = reference.kind
            if index > 0, let previous = unquote(lines[index - 1]), isMediaLabel(previous) {
                start -= 1; label = previous
            }
            let end = offsets[index] + (line as NSString).length
            return (NSRange(location: offsets[start], length: end - offsets[start]), MediaQuote(reference: reference, label: label))
        }
    }
    private static func isMediaLabel(_ text: String) -> Bool {
        ["📷 ", "🎵 ", "🎬 "].contains { text.hasPrefix($0) }
    }
    static func displayText(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var hidden = Set<Int>()
        let rendered = Set(mediaBlocks(in: text).suffix(4).map { $0.range.location })
        var offset = 0
        for (index, line) in lines.enumerated() {
            defer { offset += (line as NSString).length + 1 }
            if let value = unquote(line), MediaReference(uri: value) != nil {
                hidden.insert(index)
                if index > 0, let label = unquote(lines[index - 1]), isMediaLabel(label),
                   rendered.contains(offset - (lines[index - 1] as NSString).length - 1) { hidden.insert(index - 1) }
            }
        }
        guard !hidden.isEmpty else { return text }
        return lines.enumerated().filter { !hidden.contains($0.offset) }.map { $0.element }.joined(separator: "\n")
            .trimmingCharacters(in: .newlines)
    }
}
