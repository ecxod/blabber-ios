import Foundation
import Martin

enum MucManagementChecks {
    static func run() {
        let room = BareJID("room@conference.example.test")
        let muted = MucManagementRequest.iq(room: room, action: .mute, nickname: "A <& nickname", jid: nil, reason: "Please pause <&>")!
        let query = muted.findChild(name: "query", xmlns: "http://jabber.org/protocol/muc#admin")!
        let item = query.findChild(name: "item")!
        precondition(muted.to?.bareJid == room && muted.type == .set)
        precondition(item.getAttribute("nick") == "A <& nickname" && item.getAttribute("role") == "visitor")
        precondition(item.getAttribute("jid") == nil && item.getAttribute("affiliation") == nil, "A session role must never become an affiliation/JID mutation")
        precondition(item.findChild(name: "reason")?.value == "Please pause <&>")
        let banned = MucManagementRequest.iq(room: room, action: .ban, nickname: "Nickname", jid: BareJID("member@example.test"), reason: nil)!
        let ban = banned.findChild(name: "query", xmlns: "http://jabber.org/protocol/muc#admin")!.findChild(name: "item")!
        precondition(ban.getAttribute("jid") == "member@example.test" && ban.getAttribute("affiliation") == "outcast")
        precondition(ban.getAttribute("nick") == nil && ban.getAttribute("role") == nil)
        precondition(MucManagementRequest.iq(room: room, action: .ban, nickname: "Anonymous", jid: nil, reason: nil) == nil)
        precondition(MucManagementRequest.iq(room: room, action: .kick, nickname: nil, jid: BareJID("member@example.test"), reason: nil) == nil)

        let form = JabberDataElement(type: .form)
        form.addField(HiddenField(name: "FORM_TYPE")).value = "http://jabber.org/protocol/muc#roomconfig"
        form.addField(TextSingleField(name: "muc#roomconfig_roomname", value: "Original name"))
        form.addField(TextSingleField(name: "muc#roomconfig_roomsecret", value: "synthetic-password"))
        form.addField(TextSingleField(name: "server#custom", value: "keep this"))
        form.addField(BooleanField(name: "muc#roomconfig_persistentroom", value: true))
        form.addField(BooleanField(name: "muc#roomconfig_publicroom", value: true))
        form.addField(BooleanField(name: "muc#roomconfig_membersonly", value: false))
        let visibility = form.addField(ListSingleField(name: "muc#roomconfig_whois"))
        visibility.value = "moderators"
        precondition(MucManagementRequest.prepareEncryption(form))
        let members: BooleanField = form.getField(named: "muc#roomconfig_membersonly")!
        let listed: BooleanField = form.getField(named: "muc#roomconfig_publicroom")!
        let secret: TextSingleField = form.getField(named: "muc#roomconfig_roomsecret")!
        let custom: TextSingleField = form.getField(named: "server#custom")!
        let persistent: BooleanField = form.getField(named: "muc#roomconfig_persistentroom")!
        precondition(members.value && !listed.value && visibility.value == "anyone")
        precondition(secret.value == "synthetic-password" && custom.value == "keep this" && persistent.value, "Privacy conversion must preserve unrelated server fields")
        form.removeField(named: "muc#roomconfig_whois")
        members.value = false; listed.value = true
        precondition(!MucManagementRequest.prepareEncryption(form) && !members.value && listed.value, "Missing server fields must not produce a partial privacy change")
        let restricted = ListSingleField(name: "muc#roomconfig_whois")
        let option = Element(name: "option")
        option.addChild(Element(name: "value", cdata: "moderators"))
        restricted.element.addChild(option)
        form.addField(restricted)
        precondition(!MucManagementRequest.prepareEncryption(form) && !members.value && listed.value, "Do not add memberships when the server does not offer non-anonymous mode")
        print("MUC admin IQs and privacy forms passed: role/affiliation distinction, anonymous targets and preservation of existing room settings")
    }
}
