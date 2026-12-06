import Foundation

@main
struct ICEServerURITests {
    static func main() {
        func uri(_ type: String, _ transport: String?, port: UInt16? = 3478, credentials: Bool = false) -> String? {
            ICEServerURI.make(type: type, host: "turn.xmpp.de", port: port, transport: transport, hasCredentials: credentials)
        }
        precondition(uri("stun", "udp") == "stun:turn.xmpp.de:3478", "STUN/UDP inherited a transport query that prevents peer creation")
        precondition(uri("stun", nil, port: nil) == "stun:turn.xmpp.de")
        precondition(uri("stun", "tcp") == nil, "STUN/TCP was incorrectly reinterpreted as UDP")
        precondition(uri("stuns", "tcp", port: 5349) == "stuns:turn.xmpp.de:5349")
        precondition(uri("stuns", "udp") == nil)
        precondition(uri("turn", "udp", credentials: true) == "turn:turn.xmpp.de:3478?transport=udp")
        precondition(uri("turn", "tcp", credentials: true) == "turn:turn.xmpp.de:3478?transport=tcp")
        precondition(uri("turns", "tcp", port: 5349, credentials: true) == "turns:turn.xmpp.de:5349?transport=tcp")
        precondition(uri("turns", nil, port: nil, credentials: true) == "turns:turn.xmpp.de")
        precondition(uri("turn", "udp") == nil && uri("turns", "tcp") == nil, "Incomplete TURN credentials would make libwebrtc reject every service")
        precondition(uri("turns", "udp", credentials: true) == nil)
        precondition(uri("https", "udp") == nil && uri("stun", "quic") == nil && uri("stun", "udp", port: 0) == nil)
        precondition(ICEServerURI.make(type: "stun", host: "[2001:db8::1]", port: 3478, transport: "udp", hasCredentials: false) == "stun:[2001:db8::1]:3478")
        for host in ["", "turn.xmpp.de?x=1", "user@turn.xmpp.de", "turn.xmpp.de/path", "turn.xmpp.de\n"] {
            precondition(ICEServerURI.make(type: "stun", host: host, port: nil, transport: nil, hasCredentials: false) == nil)
        }
        print("ICE URLs PASS: no STUN queries, TURN transports, credentials, TLS, ports, IPv6 and invalid inputs")
    }
}
