import Foundation

/// RFC 7064 STUN URLs have no query. Only TURN (RFC 7065) carries
/// ?transport=; a single malformed URL makes libwebrtc reject the entire peer.
enum ICEServerURI {
    static func make(type: String, host: String, port: UInt16?, transport: String?, hasCredentials: Bool) -> String? {
        guard ["stun", "stuns", "turn", "turns"].contains(type), !host.isEmpty,
              host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !host.contains(where: { "/?#@\\".contains($0) }),
              port != 0, transport == nil || transport == "udp" || transport == "tcp" else { return nil }
        // Plain STUN is UDP in this WebRTC stack. Do not silently reinterpret
        // a separately advertised STUN/TCP service as a UDP endpoint.
        if type == "stun" && transport == "tcp" { return nil }
        if type.hasSuffix("s") && transport == "udp" { return nil }
        if type.hasPrefix("turn") && !hasCredentials { return nil }
        let address = host + (port.map { ":" + String($0) } ?? "")
        let query = type.hasPrefix("turn") ? (transport.map { "?transport=" + $0 } ?? "") : ""
        return type + ":" + address + query
    }
}
