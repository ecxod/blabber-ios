//
// MucChatOccupantsTableViewController.swift
//
// Siskin IM
// Copyright (C) 2016 "Tigase, Inc." <office@tigase.com>
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. Look for COPYING file in the top folder.
// If not, see https://www.gnu.org/licenses/.
//

import UIKit
import Martin
import Combine

class MucChatOccupantsTableViewController: UITableViewController {
    
    private class ParticipantsGroup: Equatable, Hashable {
        static func == (lhs: ParticipantsGroup, rhs: ParticipantsGroup) -> Bool {
            return lhs.role == rhs.role;
        }
        
        let role: MucRole;
        var participants: [MucOccupant];
        
        func hash(into hasher: inout Hasher) {
            hasher.combine(role);
        }
        
        @available(iOS 13.0, *)
        var image: UIImage? {
            switch role {
            case .moderator:
                return BlabberIconStyle.image(systemName: "rosette");
            case .participant:
                return BlabberIconStyle.image(systemName: "person.3");
            case .visitor:
                return BlabberIconStyle.image(systemName: "theatermasks");
            case .none:
                return nil;
            }
        }
        
        var label: String {
            switch role {
            case .moderator:
                return NSLocalizedString("Moderators", comment: "list of users with this role");
            case .participant:
                return NSLocalizedString("Participants", comment: "list of users with this role");
            case .visitor:
                return NSLocalizedString("Visitors", comment: "list of users with this role");
            case .none:
                return NSLocalizedString("None", comment: "list of users with this role");
            }
        }
        
        var labelAttributedString: NSAttributedString {
            if #available(macOS 11.0, *) {
                let text = NSMutableAttributedString(string: "");
                if let image = self.image {
                    let att = NSTextAttachment();
                    att.image = image;
                    text.append(NSAttributedString(attachment: att));
                }
                text.append(NSAttributedString(string: self.label.uppercased()));
                return text;
            } else {
                return NSAttributedString(string: self.label);
            }
        }
        
        init(role: MucRole, participants: [MucOccupant] = []) {
            self.role = role;
            self.participants = participants;
        }
    }
    
    var room: Room! {
        didSet {
            cancellables.removeAll()
            presenceObservers.removeAll()
            room.occupantsPublisher.throttle(for: 0.1, scheduler: DispatchQueue.main, latest: true).sink { [weak self] participants in
                guard let self = self else { return }
                let identities = Set(participants.map(ObjectIdentifier.init))
                self.presenceObservers = self.presenceObservers.filter { identities.contains($0.key) }
                for participant in participants where self.presenceObservers[ObjectIdentifier(participant)] == nil {
                    self.presenceObservers[ObjectIdentifier(participant)] = participant.$presence.map { presence in
                        let item = presence.findChild(name: "x", xmlns: "http://jabber.org/protocol/muc#user")?.findChild(name: "item")
                        return (item?.getAttribute("role") ?? "none") + "|" + (item?.getAttribute("affiliation") ?? "none")
                    }.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
                        guard let self = self else { return }
                        self.update(participants: self.room.occupants)
                    }
                }
                self.update(participants: participants)
            }.store(in: &cancellables)
            room.$affiliation.combineLatest(room.statePublisher).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateManagementButton() }.store(in: &cancellables)
        }
    }

    var mentionOccupant: ((String)->Void)? = nil;
    
    private var cancellables: Set<AnyCancellable> = [];
    private var presenceObservers: [ObjectIdentifier: AnyCancellable] = [:]
    private var groups: [ParticipantsGroup] = [
    ];
    private let allRoles: [MucRole] = [.moderator, .participant, .visitor];

    override func viewDidLoad() {
        super.viewDidLoad()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        tableView.reloadData()
        updateManagementButton()
    }
    private func updateManagementButton() {
        if room.state == .joined, room.context?.isConnected == true, [MucAffiliation.owner, .admin].contains(room.affiliation) {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: NSLocalizedString("Members and bans", comment: "MUC management"), style: .plain, target: self, action: #selector(manageMembers))
            navigationItem.rightBarButtonItem?.accessibilityIdentifier = "groupMembersAndBans"
        } else { navigationItem.rightBarButtonItem = nil }
    }
    @objc private func manageMembers() {
        navigationController?.pushViewController(MucMemberManagementController(room: room), animated: true)
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated);
    }
    
    private func update(participants: [MucOccupant]) {
        // A role change can add/remove whole sections. Reload one coherent
        // snapshot instead of mixing old section indexes with new role groups.
        groups = allRoles.map { role in
            ParticipantsGroup(role: role, participants: participants.filter { $0.role == role }.sorted { $0.nickname.localizedCaseInsensitiveCompare($1.nickname) == .orderedAscending })
        }.filter { !$0.participants.isEmpty }
        tableView.reloadData()
    }

    // MARK: - Table view data source

    override func numberOfSections(in: UITableView) -> Int {
        return groups.count;
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return groups[section].participants.count;
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return groups[section].label;
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return nil;
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "MucChatOccupantsTableViewCell", for: indexPath as IndexPath) as! MucChatOccupantsTableViewCell;
        
        let occupant = groups[indexPath.section].participants[indexPath.row];
        cell.set(occupant: occupant, in: self.room);
        
        return cell
    }
    
    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return false;
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true);
        
        let occupant = groups[indexPath.section].participants[indexPath.row];

        if let fn = mentionOccupant {
            fn(occupant.nickname)
            navigationController?.popViewController(animated: true)
            return
        }
        let target = MucMemberActions.Target(occupant)
        let alert = UIAlertController(title: occupant.nickname, message: MucManagementPolicy.affiliationTitle(occupant.affiliation.rawValue), preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Private message", comment: ""), style: .default) { [weak self] _ in self?.privateMessage(to: occupant) })
        for action in MucMemberActions.policy(room: room, target: target).actions {
            alert.addAction(UIAlertAction(title: action.title, style: action.destructive ? .destructive : .default) { [weak self] _ in
                guard let self = self else { return }
                MucMemberActions.confirm(action, room: self.room, target: target, host: self)
            })
        }
        if room.role == .moderator && !room.roomFeatures.contains(.moderated) {
            alert.message = (alert.message ?? "") + "\n\n" + NSLocalizedString("Muting requires a moderated group. An owner can enable this in group settings.", comment: "MUC muting prerequisite")
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.popoverPresentationController?.sourceView = tableView
        alert.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
        present(alert, animated: true)
    }

    private func privateMessage(to participant: MucOccupant) {
        let details = String.localizedStringWithFormat(NSLocalizedString("Enter message to send to: %@", comment: ""), participant.nickname)
            + "\n\n" + NSLocalizedString("This MUC private message is relayed through the room without end-to-end encryption.", comment: "")
        let alert = UIAlertController(title: NSLocalizedString("Private message", comment: ""), message: details, preferredStyle: .alert)
        alert.addTextField(configurationHandler: nil)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Send", comment: ""), style: .default) { [weak self, weak alert] _ in
            guard let self = self, let text = alert?.textFields?.first?.text else { return }
            self.room.sendPrivateMessage(to: participant, text: text)
        })
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        present(alert, animated: true)
    }

    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard room.state == .joined else { return nil }
        let participant = groups[indexPath.section].participants[indexPath.row]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self = self else { return nil }
            var actions = MucMemberActions.menu(room: self.room, target: .init(participant), host: self)
            actions.insert(UIAction(title: NSLocalizedString("Private message", comment: "")) { [weak self] _ in self?.privateMessage(to: participant) }, at: 0)
            return UIMenu(title: participant.nickname, children: actions)
        }
    }

    /*
    // Override to support editing the table view.
    override func tableView(tableView: UITableView, commitEditingStyle editingStyle: UITableViewCellEditingStyle, forRowAtIndexPath indexPath: NSIndexPath) {
        if editingStyle == .Delete {
            // Delete the row from the data source
            tableView.deleteRowsAtIndexPaths([indexPath], withRowAnimation: .Fade)
        } else if editingStyle == .Insert {
            // Create a new instance of the appropriate class, insert it into the array, and add a new row to the table view
        }    
    }
    */
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if let invitationController = segue.destination as? InviteViewController ?? (segue.destination as? UINavigationController)?.visibleViewController as? InviteViewController {
            invitationController.room = self.room;
        }
    }

}
