import Foundation
import Martin

/// Nicknames identify role changes; bare JIDs identify persistent affiliations.
enum MucManagementRequest {
    static func iq(room: BareJID, action: MucManagementPolicy.Action, nickname: String?, jid: BareJID?, reason: String?) -> Iq? {
        let item = Element(name: "item")
        if let role = action.role {
            guard let nickname = nickname, !nickname.isEmpty else { return nil }
            item.setAttribute("nick", value: nickname)
            item.setAttribute("role", value: role)
        } else if let affiliation = action.affiliation {
            guard let jid = jid else { return nil }
            item.setAttribute("jid", value: jid.stringValue)
            item.setAttribute("affiliation", value: affiliation)
        } else { return nil }
        if let reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
            item.addChild(Element(name: "reason", cdata: String(reason.prefix(512))))
        }
        let iq = Iq()
        iq.id = UUID().uuidString
        iq.type = .set
        iq.to = JID(room)
        let query = Element(name: "query", xmlns: "http://jabber.org/protocol/muc#admin")
        query.addChild(item)
        iq.addChild(query)
        return iq
    }

    /// Modify the server's full form in place, preserving password, persistence,
    /// logging, custom fields and all other settings not selected by the owner.
    static func prepareEncryption(_ form: JabberDataElement) -> Bool {
        guard let members: BooleanField = form.getField(named: "muc#roomconfig_membersonly"),
              let listed: BooleanField = form.getField(named: "muc#roomconfig_publicroom") else { return false }
        let visibility: Field? = form.getField(named: "muc#roomconfig_whois")
        guard visibility is ListSingleField || visibility is TextSingleField else { return false }
        let choices = visibility?.element.getChildren(name: "option").compactMap { $0.findChild(name: "value")?.value } ?? []
        guard choices.isEmpty || choices.contains("anyone") else { return false }
        members.value = true
        listed.value = false
        if let field = visibility as? ListSingleField { field.value = "anyone" }
        if let field = visibility as? TextSingleField { field.value = "anyone" }
        return true
    }
}
