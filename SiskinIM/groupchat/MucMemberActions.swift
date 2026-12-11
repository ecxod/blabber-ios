import UIKit
import Martin

/// Revalidate the actor and the occupant's identity at confirmation time.
enum MucMemberActions {
    struct Target {
        let jid: BareJID?
        let nickname: String?
        let affiliation: String
        let role: String
        let occupant: MucOccupant?
        var name: String { nickname ?? jid?.stringValue ?? "" }
        init(_ occupant: MucOccupant) {
            jid = occupant.jid?.bareJid; nickname = occupant.nickname
            affiliation = occupant.affiliation.rawValue; role = occupant.role.rawValue
            self.occupant = occupant
        }
        init(jid: BareJID, affiliation: String) {
            self.jid = jid; nickname = nil; self.affiliation = affiliation; role = "none"; occupant = nil
        }
    }
    static func policy(room: Room, target: Target) -> MucManagementPolicy {
        let current = target.occupant.map(Target.init) ?? target
        return .init(affiliation: room.affiliation.rawValue, role: room.role.rawValue,
            targetAffiliation: current.affiliation, targetRole: current.role,
            isSelf: current.jid == room.account || current.nickname == room.nickname,
            hasRealJID: current.jid != nil, moderated: room.roomFeatures.contains(.moderated))
    }
    static func menu(room: Room, target: Target, host: UIViewController, completion: @escaping () -> Void = {}) -> [UIAction] {
        guard room.state == .joined, room.context?.isConnected == true else { return [] }
        return policy(room: room, target: target).actions.map { action in
            UIAction(title: action.title, attributes: action.destructive ? [.destructive] : []) { [weak host] _ in
                guard let host = host else { return }
                confirm(action, room: room, target: target, host: host, completion: completion)
            }
        }
    }
    static func confirm(_ action: MucManagementPolicy.Action, room: Room, target: Target, host: UIViewController, completion: @escaping () -> Void = {}) {
        guard policy(room: room, target: target).allows(action) else { return }
        var message = target.name
        if [.makeModerator, .removeModerator].contains(action) {
            message += "\n\n" + NSLocalizedString("This role applies to the participant's current visit. Administrator and owner rights persist across visits.", comment: "MUC role lifetime")
        }
        if action == .makeOwner {
            message += "\n\n" + NSLocalizedString("Owners have full control over this group and its administrators.", comment: "MUC owner confirmation")
        }
        let alert = UIAlertController(title: action.title, message: message, preferredStyle: .alert)
        if [.kick, .ban, .mute].contains(action) {
            alert.addTextField { field in
                field.placeholder = NSLocalizedString("Reason (optional)", comment: "MUC moderation reason")
                field.accessibilityIdentifier = "groupModerationReason"
            }
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Apply", comment: ""), style: action.destructive ? .destructive : .default) { [weak host, weak alert] _ in
            guard let host = host else { return }
            guard room.state == .joined, let client = room.context as? XMPPClient, client.isConnected,
                  policy(room: room, target: target).allows(action) else {
                error(NSLocalizedString("Your group permissions have changed. Refresh the member list.", comment: "MUC stale permission"), host: host); return
            }
            if let occupant = target.occupant {
                guard room.occupant(nickname: occupant.nickname) === occupant,
                      action.affiliation == nil || occupant.jid?.bareJid == target.jid else {
                    error(NSLocalizedString("The participant is no longer available in this room.", comment: "MUC stale participant"), host: host); return
                }
            }
            guard let iq = MucManagementRequest.iq(room: room.jid, action: action, nickname: target.nickname,
                jid: target.jid, reason: alert?.textFields?.first?.text) else { return }
            client.writer.write(iq, timeout: 15) { (result: Result<Iq, XMPPError>) in
                if case .success = result, action.affiliation != nil { room.refreshEncryptionMembers() }
                DispatchQueue.main.async {
                    switch result {
                    case .success: completion()
                    case .failure(let failure): error(failure.localizedDescription, host: host)
                    }
                }
            }
        })
        host.present(alert, animated: true)
    }
    static func error(_ message: String, host: UIViewController) {
        guard host.presentedViewController == nil else { return }
        let alert = UIAlertController(title: NSLocalizedString("Group change failed", comment: "MUC error"), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        host.present(alert, animated: true)
    }
}
