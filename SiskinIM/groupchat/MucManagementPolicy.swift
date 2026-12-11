import Foundation

/// XEP-0045 keeps room affiliations separate from temporary occupant roles.
struct MucManagementPolicy {
    enum Action: String, CaseIterable {
        case makeModerator, removeModerator, makeAdmin, makeOwner, makeMember, removeMembership, unban, mute, unmute, kick, ban
        var title: String {
            let key: String
            switch self {
            case .makeModerator: key = "Make moderator"
            case .removeModerator: key = "Remove moderator role"
            case .makeAdmin: key = "Make administrator"
            case .makeOwner: key = "Make owner"
            case .makeMember: key = "Make member"
            case .removeMembership: key = "Remove membership"
            case .unban: key = "Remove ban"
            case .mute: key = "Mute participant"
            case .unmute: key = "Allow participant to speak"
            case .kick: key = "Kick participant"
            case .ban: key = "Ban user"
            }
            return NSLocalizedString(key, comment: "MUC member management action")
        }
        var role: String? {
            switch self {
            case .makeModerator: return "moderator"
            case .removeModerator, .unmute: return "participant"
            case .mute: return "visitor"
            case .kick: return "none"
            default: return nil
            }
        }
        var affiliation: String? {
            switch self {
            case .makeAdmin: return "admin"
            case .makeOwner: return "owner"
            case .makeMember: return "member"
            case .removeMembership, .unban: return "none"
            case .ban: return "outcast"
            default: return nil
            }
        }
        var destructive: Bool { [.removeModerator, .removeMembership, .mute, .kick, .ban].contains(self) }
    }
    let affiliation: String
    let role: String
    let targetAffiliation: String
    let targetRole: String
    let isSelf: Bool
    let hasRealJID: Bool
    let moderated: Bool

    private var owner: Bool { affiliation == "owner" }
    private var admin: Bool { owner || affiliation == "admin" }
    private var moderator: Bool { admin || role == "moderator" }
    private var protectedTarget: Bool { ["owner", "admin"].contains(targetAffiliation) }
    private func rank(_ value: String) -> Int { ["outcast": -1, "none": 0, "member": 1, "admin": 2, "owner": 3][value] ?? 0 }

    func allows(_ action: Action) -> Bool {
        // Self-demotion/ban is deliberately separate from member management;
        // the owner can appoint another owner without risking the last owner.
        guard !isSelf else { return false }
        switch action {
        case .makeAdmin: return owner && hasRealJID && targetAffiliation != "admin"
        case .makeOwner: return owner && hasRealJID && targetAffiliation != "owner"
        case .makeMember:
            return hasRealJID && targetAffiliation != "member" && (owner || (admin && !protectedTarget))
        case .removeMembership:
            return hasRealJID && ["member", "admin", "owner"].contains(targetAffiliation) && (owner || (admin && targetAffiliation == "member"))
        case .unban: return admin && hasRealJID && targetAffiliation == "outcast"
        case .ban: return admin && hasRealJID && targetAffiliation != "outcast" && (owner || !protectedTarget)
        case .makeModerator: return admin && targetRole != "none" && targetRole != "moderator" && !protectedTarget
        case .removeModerator: return admin && targetRole == "moderator" && !protectedTarget
        case .mute:
            return moderated && moderator && !protectedTarget && targetRole == "participant" && rank(affiliation) >= rank(targetAffiliation)
        case .unmute:
            return moderator && targetRole == "visitor" && !protectedTarget && rank(affiliation) >= rank(targetAffiliation)
        case .kick:
            return moderator && targetRole != "none" && rank(affiliation) >= rank(targetAffiliation) && (targetRole != "moderator" || admin)
        }
    }
    var actions: [Action] { Action.allCases.filter { allows($0) } }

    static func affiliationTitle(_ value: String) -> String {
        let key = ["owner": "Owner", "admin": "Administrator", "member": "Member", "outcast": "Banned", "none": "No membership"][value] ?? "No membership"
        return NSLocalizedString(key, comment: "MUC affiliation")
    }
}
