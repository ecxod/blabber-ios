//
// ContactsSettingsViewController.swift
//
// Siskin IM
// Copyright (C) 2017 "Tigase, Inc." <office@tigase.com>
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

class ContactsSettingsViewController: UITableViewController {
    
    let tree: [[SettingsEnum]] = [
        [SettingsEnum.rosterType, SettingsEnum.rosterDisplayHiddenGroup, .contactGroups],
        [SettingsEnum.autoSubscribeOnAcceptedSubscriptionRequest, .blockedContacts],
        [.localContactsEnabled, .linkedContacts],
        ];
    
    override func viewDidLoad() {
        super.viewDidLoad();
        tableView.rowHeight = UITableView.automaticDimension;
        tableView.estimatedRowHeight = 56;
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar);
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return tree.count;
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return tree[section].count;
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return NSLocalizedString("Display", comment: "section label");
        case 1:
            return NSLocalizedString("General", comment: "section label");
        case 2:
            return NSLocalizedString("Address book", comment: "local contacts");
        default:
            return nil;
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 2 else { return nil };
        return NSLocalizedString("Use selected iPhone contact names and photos locally. No address book upload. CardDAV accounts are configured in iPhone Settings. Existing XMPP names and profiles stay unchanged.", comment: "local contacts privacy and source");
    }
    
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let setting = tree[indexPath.section][indexPath.row];
        switch setting {
        case .contactGroups:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString("Contact groups", comment: "roster groups")
            cell.accessoryType = .disclosureIndicator
            cell.accessibilityIdentifier = "manageContactGroups"
            return cell
        case .rosterType:
            let cell = tableView.dequeueReusableCell(withIdentifier: "RosterTypeTableViewCell", for: indexPath ) as! SwitchTableViewCell;
            cell.bind({ cell in
                cell.assign(from: Settings.$rosterType.map({ $0 == .grouped ? true : false }).eraseToAnyPublisher());
                cell.sink(map: { $0 ? .grouped : .flat }, to: \.rosterType, on: Settings);
            })
            return cell;
        case .rosterDisplayHiddenGroup:
            let cell = tableView.dequeueReusableCell(withIdentifier: "RosterHiddenGroupTableViewCell", for: indexPath) as! SwitchTableViewCell;
            cell.bind({ cell in
                cell.assign(from: Settings.$rosterDisplayHiddenGroup);
                cell.sink(to: \.rosterDisplayHiddenGroup, on: Settings);
            })
            return cell;
        case .autoSubscribeOnAcceptedSubscriptionRequest:
            let cell = tableView.dequeueReusableCell(withIdentifier: "AutoSubscribeOnAcceptedSubscriptionRequestTableViewCell", for: indexPath) as! SwitchTableViewCell;
            cell.bind({ cell in
                cell.assign(from: Settings.$autoSubscribeOnAcceptedSubscriptionRequest);
                cell.sink(to: \.autoSubscribeOnAcceptedSubscriptionRequest, on: Settings);
            });
            return cell;
        case .blockedContacts:
            return tableView.dequeueReusableCell(withIdentifier: "BlockedContactsTableViewCell", for: indexPath);
        case .localContactsEnabled:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil);
            cell.textLabel?.text = NSLocalizedString("Use address book", comment: "enable local names and photos");
            cell.textLabel?.numberOfLines = 0;
            let toggle = UISwitch();
            toggle.isOn = LocalContactOverrides.shared.enabled;
            toggle.accessibilityIdentifier = "localContactsEnabled";
            toggle.addTarget(self, action: #selector(localContactsChanged(_:)), for: .valueChanged);
            cell.accessoryView = toggle;
            cell.selectionStyle = .none;
            return cell;
        case .linkedContacts:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil);
            cell.textLabel?.text = NSLocalizedString("Link contacts", comment: "local address book links");
            cell.accessoryType = .disclosureIndicator;
            cell.accessibilityIdentifier = "linkLocalContacts";
            return cell;
        }
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath as IndexPath, animated: true);
        if tree[indexPath.section][indexPath.row] == .contactGroups {
            navigationController?.pushViewController(ContactGroupsViewController(style: .insetGrouped), animated: true)
        }
        if tree[indexPath.section][indexPath.row] == .linkedContacts {
            navigationController?.pushViewController(LocalContactsViewController(style: .insetGrouped), animated: true);
        };
    }

    @objc private func localContactsChanged(_ toggle: UISwitch) {
        do { try LocalContactOverrides.shared.setEnabled(toggle.isOn) }
        catch {
            toggle.isOn = LocalContactOverrides.shared.enabled;
            let alert = UIAlertController(title: NSLocalizedString("Address book", comment: "local contacts"), message: NSLocalizedString("The contact link could not be saved. Please try again.", comment: "local link save error"), preferredStyle: .alert);
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "button"), style: .default));
            present(alert, animated: true);
        };
    }
    
    internal enum SettingsEnum: Int {
        case rosterType = 0
        case rosterDisplayHiddenGroup = 1
        case autoSubscribeOnAcceptedSubscriptionRequest = 2
        case blockedContacts = 3
        case localContactsEnabled = 4
        case linkedContacts = 5
        case contactGroups = 6
    }
}

