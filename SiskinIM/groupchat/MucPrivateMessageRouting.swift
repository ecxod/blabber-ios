import Martin

enum MucPrivateMessageRouting {
    static let feature = "http://jabber.org/protocol/muc"
    static let userNamespace = "http://jabber.org/protocol/muc#user"

    /// Only call with a room already known to this account. Older MUC services
    /// may omit x/muc#user, so the full occupant address is authoritative here.
    static func belongsToRoom(_ message: Message, room: BareJID, account: BareJID) -> Bool {
        guard message.type == .chat || message.type == .normal || message.type == nil,
              let from = message.from, from.bareJid == room, from.bareJid != account,
              let nick = from.resource, !nick.isEmpty else { return false }
        if let to = message.to, to.bareJid != account { return false }
        return true
    }

    /// Also used for Carbons and MAM: every device must preserve the private
    /// recipient when an older sender/service omitted the optional marker.
    static func normalizeMarker(_ message: Message, room: BareJID, account: BareJID) {
        guard message.type == .chat || message.type == .normal || message.type == nil else { return }
        let incoming = belongsToRoom(message, room: room, account: account)
        let outgoing = message.from?.bareJid == account && message.to?.bareJid == room && !(message.to?.resource?.isEmpty ?? true)
        if incoming || outgoing, message.findChild(name: "x", xmlns: userNamespace) == nil {
            message.addChild(Element(name: "x", xmlns: userNamespace))
        }
    }
}
