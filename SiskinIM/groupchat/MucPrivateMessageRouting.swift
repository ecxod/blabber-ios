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
}
