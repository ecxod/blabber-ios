import Foundation
import Martin

/// Signs available presence, including MUC joins, on the real outgoing path.
/// Message bodies and unavailable/subscription presence are left untouched.
final class OpenPGPLegacyPresenceModule: XmppModuleBase, XmppModule, XmppStanzaFilter {
    static let ID = "de.xmpp.blabber.pgp27.presence"
    let criteria = Criteria.empty()
    let features: [String] = [] // XEP-0027 discovers support through signed presence.
    func process(stanza: Stanza) throws { }
    func processIncoming(stanza: Stanza) -> Bool { false }
    func processOutgoing(stanza: Stanza) {
        guard let presence = stanza as? Presence, [nil, "available"].contains(presence.element.getAttribute("type")), let account = context?.userBareJid else { return }
        presence.element.removeChildren { $0.name == "x" && $0.xmlns == "jabber:x:signed" }
        if let signature = OpenPGPLegacyService.shared.presenceSignature(account: account, status: presence.status) { presence.addChild(signature) }
    }
}
