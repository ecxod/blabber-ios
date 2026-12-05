import Foundation
import Martin

enum PrivateGroupProtection {
    case encrypted
    case openpgp
    case unencrypted

    static let defaultValue: PrivateGroupProtection = .encrypted
}

/// A private room remains invitation-only with either message protection choice.
struct GroupCreationConfiguration {
    let isPublic: Bool;
    let protection: PrivateGroupProtection;

    init(isPublic: Bool, protection: PrivateGroupProtection = .defaultValue) {
        self.isPublic = isPublic;
        self.protection = protection;
    }
    var usesOpenPGP: Bool { !isPublic && protection == .openpgp }
    var usesOMEMO: Bool { !isPublic && protection == .encrypted }

    func form(name: String) -> JabberDataElement {
        let form = JabberDataElement(type: .submit);
        form.addField(HiddenField(name: "FORM_TYPE")).value = "http://jabber.org/protocol/muc#roomconfig";
        form.addField(TextSingleField(name: "muc#roomconfig_roomname", value: name));
        form.addField(BooleanField(name: "muc#roomconfig_membersonly", value: !isPublic));
        form.addField(BooleanField(name: "muc#roomconfig_publicroom", value: isPublic));
        form.addField(TextSingleField(name: "muc#roomconfig_whois", value: isPublic ? "moderators" : "anyone"));
        return form;
    }
    func accepts(features: [String]) -> Bool {
        guard !isPublic else { return true };
        // Check server-confirmed privacy and real-JID visibility, never assume it.
        return Set(["muc_membersonly", "muc_nonanonymous", "muc_hidden"]).isSubset(of: Set(features));
    }
}
