import Foundation
import Martin

enum GroupCreationChecks {
    static func run() {
        let valid = ["muc_membersonly", "muc_nonanonymous", "muc_hidden"];
        let defaultGroup = GroupCreationConfiguration(isPublic: false);
        precondition(defaultGroup.usesOMEMO, "New private groups default to OMEMO");
        for protection: PrivateGroupProtection in [.encrypted, .openpgp, .unencrypted] {
            let config = GroupCreationConfiguration(isPublic: false, protection: protection);
            let form = config.form(name: "Private test group");
            precondition((form.getField(named: "muc#roomconfig_membersonly") as? BooleanField)?.value == true);
            precondition((form.getField(named: "muc#roomconfig_publicroom") as? BooleanField)?.value == false);
            precondition((form.getField(named: "muc#roomconfig_whois") as? TextSingleField)?.value == "anyone");
            precondition((form.getField(named: "muc#roomconfig_roomname") as? TextSingleField)?.value == "Private test group");
            precondition(config.usesOMEMO == (protection == .encrypted));
            precondition(config.usesOpenPGP == (protection == .openpgp));
            precondition(config.accepts(features: valid));
            for missing in valid {
                precondition(!config.accepts(features: valid.filter { $0 != missing }), "Reject a server which did not confirm private room settings");
            };
            precondition(!config.accepts(features: []));
        };
        let publicGroup = GroupCreationConfiguration(isPublic: true);
        precondition(!publicGroup.usesOMEMO, "Public rooms keep their existing encryption behavior");
        let publicForm = publicGroup.form(name: "Public test group");
        precondition((publicForm.getField(named: "muc#roomconfig_membersonly") as? BooleanField)?.value == false);
        precondition((publicForm.getField(named: "muc#roomconfig_publicroom") as? BooleanField)?.value == true);
        precondition((publicForm.getField(named: "muc#roomconfig_whois") as? TextSingleField)?.value == "moderators");
        print("Private group creation passed: default OMEMO, explicit unencrypted choice, invitation-only privacy, actual form fields and server feature verification");
    }
}
