import Foundation
import Martin

enum MucPrivateMessageChecks {
    static func run() {
        let account = BareJID("receiver@example.test")
        let room = BareJID("room@conference.example.test")
        let incoming = Message()
        incoming.from = room.with(resource: "Other nick")
        incoming.to = account.with(resource: "phone")
        incoming.type = .chat
        incoming.body = "Synthetic private message"
        precondition(MucPrivateMessageRouting.belongsToRoom(incoming, room: room, account: account), "Legacy PM without x must route to the known room")
        incoming.addChild(Element(name: "x", xmlns: MucPrivateMessageRouting.userNamespace))
        precondition(MucPrivateMessageRouting.belongsToRoom(incoming, room: room, account: account))
        incoming.type = .groupchat
        precondition(!MucPrivateMessageRouting.belongsToRoom(incoming, room: room, account: account), "Public room messages use the regular MUC module")
        incoming.type = .chat
        incoming.from = JID(room)
        precondition(!MucPrivateMessageRouting.belongsToRoom(incoming, room: room, account: account), "A bare room address is not an occupant PM")
        incoming.from = JID("friend@example.test/device")
        precondition(!MucPrivateMessageRouting.belongsToRoom(incoming, room: room, account: account), "A marker must not turn a direct chat into a room PM")
        incoming.from = room.with(resource: "Other nick")
        incoming.to = JID("different@example.test/device")
        precondition(!MucPrivateMessageRouting.belongsToRoom(incoming, room: room, account: account), "Never accept another account's PM")

        let client = XMPPClient()
        client.connectionConfiguration.userJid = account
        let muc = RoomBase(context: client, jid: room, nickname: "Me", password: nil, dispatcher: QueueDispatcher(label: "synthetic-muc-pm"))
        let outgoing = muc.createPrivateMessage("Synthetic reply", recipientNickname: "Other nick")
        precondition(outgoing.type == .chat && outgoing.to == room.with(resource: "Other nick"), "PM must target a full occupant address, never the room")
        precondition(outgoing.findChild(name: "x", xmlns: MucPrivateMessageRouting.userNamespace) != nil)
        precondition(outgoing.body == "Synthetic reply")
        precondition(outgoing.findChild(name: "openpgp", xmlns: "urn:xmpp:openpgp:0") == nil)
        precondition(outgoing.findChild(name: "encrypted", xmlns: "eu.siacs.conversations.axolotl") == nil)
        let caps = CapabilitiesModule(additionalFeatures: [.init(rawValue: MucPrivateMessageRouting.feature)])
        precondition(caps.features.contains("http://jabber.org/protocol/muc"))
        print("MUC PM checks passed: real Martin wire format, full occupant addressing, legacy marker handling, account/type boundaries and capability declaration; no network messages sent")
    }
}
