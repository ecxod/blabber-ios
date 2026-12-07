//
// NotificationSettingsViewController.swift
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
import Combine
import Shared

class NotificationSettingsViewController: UITableViewController {
    
    private var cancellables: Set<AnyCancellable> = [];
    
    private var items: [[SettingsEnum]] = [[.pushNotifications],[.groupNotifications],[.notificationsFromUnknown]];

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar);
        tableView.reloadData();
    }

    static func labelForGroupNotifications(_ value: ConversationNotification) -> String {
        switch value {
        case .always: return NSLocalizedString("All messages", comment: "group notification choice");
        case .mention: return NSLocalizedString("Only mentions", comment: "group notification choice");
        case .none: return NSLocalizedString("Off", comment: "group notification choice");
        }
    }

    static func labelForGroupOverride(_ value: ConversationNotification?) -> String {
        guard let value = value else {
            return NSLocalizedString("Use app setting", comment: "group notification inheritance");
        }
        return labelForGroupNotifications(value);
    }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return items.count;
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items[section].count;
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            if UIApplication.shared.isRegisteredForRemoteNotifications {
                return NSLocalizedString("Receive notifications of new messages or calls while Blabber is in the background. Notifications are forwarded via push-blabber.xmpp.de and Apple Push Notification service.", comment: "push notifications option description");
            } else {
                return NSLocalizedString("You need to allow application to show notifications and for background refresh.", comment: "push notifications not allowed warning")
            }
        case 1:
            return NSLocalizedString("Default for group chats. Individual group settings take precedence. Direct messages are unaffected.", comment: "group notification default description");
        case 2:
            return NSLocalizedString("Show notifications from people not in your contact list", comment: "notifications from unknown description");
        default:
            return nil;
        }
    }
        
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = items[indexPath.section][indexPath.row];
        switch item {
        case .groupNotifications:
            let cell = tableView.dequeueReusableCell(withIdentifier: "GroupNotificationDefaultCell")
                ?? UITableViewCell(style: .value1, reuseIdentifier: "GroupNotificationDefaultCell");
            cell.textLabel?.text = NSLocalizedString("Groups", comment: "group notification setting");
            cell.detailTextLabel?.text = Self.labelForGroupNotifications(Settings.groupNotifications);
            cell.accessoryType = .disclosureIndicator;
            cell.accessibilityIdentifier = "groupNotificationsSetting";
            return cell;
        case .pushNotifications:
            let cell = tableView.dequeueReusableCell(withIdentifier: "PushNotificationsTableViewCell", for: indexPath) as! SwitchTableViewCell;
            if anyAccountHasPush() && UIApplication.shared.isRegisteredForRemoteNotifications {
                cell.switchView.isEnabled = true;
                cell.bind({ c in
                    c.assign(from: Settings.$enablePush.map({ $0 ?? false}).eraseToAnyPublisher());
                    c.sink(map: { $0 as Bool? }, to: \.enablePush, on: Settings);
                })
            } else {
                cell.switchView.isOn = UIApplication.shared.isRegisteredForRemoteNotifications ? (Settings.enablePush ?? false) : false;
                cell.switchView.isEnabled = false;
            }
            return cell;
        case .notificationsFromUnknown:
            let cell = tableView.dequeueReusableCell(withIdentifier: "NotificationsFromUnknownTableViewCell", for: indexPath) as! SwitchTableViewCell;
            cell.switchView.isOn = Settings.notificationsFromUnknown;
            cancellables.removeAll();
            cell.switchView.publisher(for: \.isOn).assign(to: \.notificationsFromUnknown, on: Settings).store(in: &cancellables);
            return cell;
        }
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath as IndexPath, animated: true);
        guard case .groupNotifications = items[indexPath.section][indexPath.row] else { return };
        let picker = TablePickerViewController<ConversationNotification>(
            options: [.always, .mention, .none], value: Settings.groupNotifications,
            labelFn: Self.labelForGroupNotifications);
        picker.title = NSLocalizedString("Group notifications", comment: "group notification settings title");
        picker.sink(to: \.groupNotifications, on: Settings);
        navigationController?.pushViewController(picker, animated: true);
    }
    
    private func anyAccountHasPush() -> Bool {
        return !AccountManager.getAccounts().filter({ AccountSettings.knownServerFeatures(for: $0).contains(.push) }).isEmpty;
    }
    
    internal enum SettingsEnum {
        case pushNotifications
        case notificationsFromUnknown
        case groupNotifications
    }
    
}
