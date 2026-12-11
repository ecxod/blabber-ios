import Foundation

@main
struct MucManagementPolicyTests {
    static func main() {
        func policy(_ affiliation: String, _ role: String = "moderator", target: String = "member", targetRole: String = "participant", jid: Bool = true, selfTarget: Bool = false, moderated: Bool = true) -> MucManagementPolicy {
            .init(affiliation: affiliation, role: role, targetAffiliation: target, targetRole: targetRole, isSelf: selfTarget, hasRealJID: jid, moderated: moderated)
        }
        let owner = policy("owner")
        for action in [MucManagementPolicy.Action.makeAdmin, .makeOwner, .makeModerator, .mute, .kick, .ban] { precondition(owner.allows(action), action.rawValue) }
        let admin = policy("admin")
        precondition(admin.allows(.ban) && admin.allows(.makeModerator) && !admin.allows(.makeAdmin) && !admin.allows(.makeOwner))
        let moderator = policy("member")
        precondition(moderator.allows(.kick) && moderator.allows(.mute) && !moderator.allows(.ban) && !moderator.allows(.makeModerator))
        precondition(policy("member", "participant").actions.isEmpty, "Ordinary members must not moderate")
        precondition(policy("owner", selfTarget: true).actions.isEmpty, "Do not accidentally demote/ban the current owner")
        precondition(!policy("admin", target: "owner", targetRole: "moderator").allows(.ban))
        precondition(!policy("member", target: "admin", targetRole: "moderator").allows(.kick))
        precondition(!policy("owner", target: "admin", targetRole: "moderator").allows(.mute), "Admins/owners retain voice")
        precondition(policy("owner", target: "admin", targetRole: "moderator").allows(.makeMember))
        precondition(!policy("owner", jid: false).allows(.ban) && policy("owner", jid: false).allows(.kick), "Anonymous nicknames allow role changes but never substitute for a ban JID")
        precondition(!policy("member", moderated: false).allows(.mute), "Visitors may speak in unmoderated rooms")
        precondition(policy("member", targetRole: "visitor").allows(.unmute))
        precondition(policy("admin", target: "outcast", targetRole: "none").allows(.unban))
        precondition(policy("owner", targetRole: "none").actions.allSatisfy { $0.role == nil }, "Offline users receive affiliation changes, not nickname roles")
        let snapshot = MucMembershipSnapshot()
        let old = snapshot.invalidate()
        let current = snapshot.invalidate()
        precondition(!snapshot.commit(old, lists: [["offline@example.test"], [], ["owner@example.test"]], account: "owner@example.test"))
        precondition(snapshot.values == nil, "A stale list must not restore a banned recipient")
        precondition(!snapshot.commit(current, lists: [["offline@example.test"], ["owner@example.test"]], account: "owner@example.test"), "All three affiliations are required")
        precondition(snapshot.commit(current, lists: [["offline@example.test"], [], ["owner@example.test"]], account: "owner@example.test"))
        precondition(snapshot.values == ["offline@example.test", "owner@example.test"], "Offline members remain recipients")
        precondition(snapshot.matches(["owner@example.test", "offline@example.test"]))
        snapshot.invalidate()
        precondition(!snapshot.matches(["owner@example.test", "offline@example.test"]), "An in-flight encryption must not send to an invalidated member list")
        precondition(snapshot.values == nil && !snapshot.commit(current, lists: [["banned@example.test"], [], ["owner@example.test"]], account: "owner@example.test"))
        let incomplete = snapshot.invalidate()
        precondition(!snapshot.commit(incomplete, lists: [["member@example.test"], [], []], account: "owner@example.test"))
        print("MUC management policy: owner/admin/moderator boundaries, anonymous targets, offline affiliations, self protection and moderated-room muting passed")
    }
}
