import Foundation

// Element's parser helper declares an unused local stream delegate holder.
// This harness tests the XML layer, not a live socket or account session.
protocol XMPPStreamDelegate { }
enum SocketConnector { enum State { enum DisconnectionReason { } } }

let samples = [
    "Grüße aus München: ÄÖÜ äöü ß ẞ €",
    "äöüÄÖÜß 👩🏽‍💻 😀 <Tag> & \"Anführungszeichen\" 'apostrophe'",
    "Übergrößenträger\nZweite Zeile: schön & süß",
    "a\u{308} o\u{308} u\u{308} – zusammengesetzt und vorgefertigt: äöü"
]
var checks = 0
for sample in samples {
    let stanza = Element(name: "message", attributes: ["type": "chat", "xml:lang": "de"])
    stanza.addChild(Element(name: "body", cdata: sample))
    let bytes = Data(stanza.stringValue.utf8)
    for size in [1, 2, 3, 5, 11, bytes.count] {
        let delegate = XMPPParserDelegate()
        let parser = XMLParser(delegate: delegate)
        for offset in stride(from: 0, to: bytes.count, by: size) {
            try parser.parse(data: bytes.subdata(in: offset..<min(bytes.count, offset + size)))
        }
        guard let decoded = delegate.parsed.first?.findChild(name: "body")?.value else { fatalError("No parsed message body") }
        precondition(Array(decoded.utf8) == Array(sample.utf8), "UTF-8 message changed with chunk size \(size): \(decoded)")
        checks += 1
    }
}
print("PASS: \(checks) production Martin XML round-trips preserve German umlauts, ß, emoji, combining marks, XML escapes and byte-split UTF-8 input")
