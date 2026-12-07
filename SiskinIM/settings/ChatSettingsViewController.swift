//
// ChatSettingsViewController.swift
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
import AVFoundation

class ChatSettingsViewController: UITableViewController {

    let tree: [[SettingsEnum]] = {
            return [
            [SettingsEnum.recentsMessageLinesNo],
            [SettingsEnum.showSendButton, SettingsEnum.messageDeliveryReceipts, SettingsEnum.messageEncryption],
                [SettingsEnum.media],
                [.openpgpKeys, .omemoBlindTrust, .publicKeyservers],
                [.microphonePermission, .cameraPermission],
                [.appearance],
                [.pepProfile, .serverAnalysis]
                ];
        }();

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPermissions), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    @objc private func refreshPermissions() { tableView.reloadData() }

    deinit { NotificationCenter.default.removeObserver(self) }
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        return tree.count;
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return tree[section].count;
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return NSLocalizedString("List of messages", comment: "section label")
        case 1:
            return NSLocalizedString("Messages", comment: "section label")
        case 2:
            return NSLocalizedString("Attachments", comment: "section label")
        case 4:
            return NSLocalizedString("Microphone and camera permissions", comment: "section label")
        case 5:
            return NSLocalizedString("Appearance", comment: "section label")
        default:
            return nil;
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1 { return NSLocalizedString("With the send button visible, Return inserts a new line. Hide the button to send messages with Return.", comment: "composer send preference") }
        if section == 3 { return NSLocalizedString("Automatically accept discovered device keys. Turn off to confirm new keys manually.", comment: "OMEMO setting explanation") + "\n\n" + NSLocalizedString("Public keyservers receive the searched XMPP address and email addresses of the linked contact. Your address book stays on this iPhone. New search results need an explicit assignment to the contact.", comment: "keyserver search privacy") }
        return section == 4 ? NSLocalizedString("The switches show the actual iOS permissions. First access can be granted here. To change an existing permission, use the app's iOS settings.", comment: "permissions explanation") : nil
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let setting = tree[indexPath.section][indexPath.row];
        switch setting {
        case .serverAnalysis:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString("Server compatibility", comment: "server check title")
            cell.accessibilityIdentifier = "settings-server-analysis"
            cell.accessoryType = .disclosureIndicator
            return cell
        case .publicKeyservers:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString("Public keyserver search", comment: "PGP setting")
            cell.textLabel?.adjustsFontSizeToFitWidth = true
            cell.textLabel?.minimumScaleFactor = 0.8
            let toggle = UISwitch(); toggle.isOn = OpenPGPKeyserverSearch.enabled
            toggle.accessibilityIdentifier = "public-keyserver-search"
            toggle.addTarget(self, action: #selector(keyserverSearchChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle; cell.selectionStyle = .none
            return cell
        case .omemoBlindTrust:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString("OMEMO blind trust", comment: "OMEMO setting")
            cell.textLabel?.adjustsFontSizeToFitWidth = true
            cell.textLabel?.minimumScaleFactor = 0.8
            let toggle = UISwitch()
            toggle.isOn = OMEMOTrustPolicy.blindTrust
            toggle.accessibilityIdentifier = "omemo-blind-trust"
            toggle.addTarget(self, action: #selector(blindTrustChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none
            return cell
        case .pepProfile:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString("PEP profile and avatar", comment: "profile editor")
            cell.accessoryType = .disclosureIndicator
            return cell
        case .appearance:
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString("App appearance", comment: "app-only theme setting")
            cell.detailTextLabel?.text = Settings.appearance.description
            cell.accessoryType = .disclosureIndicator
            return cell
        case .microphonePermission, .cameraPermission:
            let camera = setting == .cameraPermission
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString(camera ? "Camera" : "Microphone", comment: "permission label")
            let toggle = UISwitch()
            toggle.tag = camera ? 1 : 0
            toggle.accessibilityIdentifier = camera ? "cameraPermission" : "microphonePermission"
            toggle.isOn = AVCaptureDevice.authorizationStatus(for: camera ? .video : .audio) == .authorized
            toggle.addTarget(self, action: #selector(permissionChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none
            return cell
        case .recentsMessageLinesNo:
            let cell = tableView.dequeueReusableCell(withIdentifier: "RecentsMessageLinesNoTableViewCell", for: indexPath ) as! StepperTableViewCell;
            cell.bind({ cell in
                cell.assign(from: Settings.$recentsMessageLinesNo, labelGenerator: { val in
                    return val == 1 ? NSLocalizedString("1 line of preview", comment: "no. of lines of messages preview label") : String.localizedStringWithFormat(NSLocalizedString("%d lines of preview", comment: "no. of lines of messages preview label"), val);
                });
                cell.sink(to: \.recentsMessageLinesNo, on: Settings);
            })
            return cell;
        case .messageDeliveryReceipts:
            let cell = tableView.dequeueReusableCell(withIdentifier: "MessageDeliveryReceiptsTableViewCell", for: indexPath) as! SwitchTableViewCell;
            cell.bind({ cell in
                cell.assign(from: Settings.$confirmMessages);
                cell.sink(to: \.confirmMessages, on: Settings);
            })
            return cell;
        case .linkPreviews:
            let cell = tableView.dequeueReusableCell(withIdentifier: "LinkPreviewsTableViewCell", for: indexPath) as! SwitchTableViewCell;
            cell.bind({ cell in
                cell.assign(from: Settings.$linkPreviews);
                cell.sink(to: \.linkPreviews, on: Settings);
            })
            return cell;
        case .showSendButton:
            let cell = SwitchTableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString("Show send button", comment: "composer send preference")
            cell.textLabel?.adjustsFontSizeToFitWidth = true
            cell.textLabel?.minimumScaleFactor = 0.8
            cell.selectionStyle = .none
            let toggle = UISwitch()
            toggle.accessibilityIdentifier = "chat-show-send-button"
            toggle.accessibilityLabel = cell.textLabel?.text
            cell.switchView = toggle
            cell.accessoryView = toggle
            toggle.addTarget(cell, action: #selector(SwitchTableViewCell.valueChanged(_:)), for: .valueChanged)
            cell.bind({ cell in
                cell.assign(from: Settings.$showSendButton);
                cell.sink(to: \.showSendButton, on: Settings);
            })
            return cell;
        case .messageEncryption:
            let cell = tableView.dequeueReusableCell(withIdentifier: "MessageEncryptionTableViewCell", for: indexPath) as! EnumTableViewCell;
            cell.bind({ cell in
                cell.assign(from: Settings.$messageEncryption);
            })
            cell.accessoryType = .disclosureIndicator;
            return cell;
        case .openpgpKeys:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil);
            cell.textLabel?.text = NSLocalizedString("OpenPGP keys and backups", comment: "");
            cell.accessoryType = .disclosureIndicator;
            return cell;
        case .media:
            let cell = tableView.dequeueReusableCell(withIdentifier: "MediaSettingsViewCell", for: indexPath);
            return cell;
        }
    }

    @objc private func keyserverSearchChanged(_ sender: UISwitch) { OpenPGPKeyserverSearch.enabled = sender.isOn }

    @objc private func blindTrustChanged(_ sender: UISwitch) {
        OMEMOTrustPolicy.blindTrust = sender.isOn
    }

    @objc private func permissionChanged(_ sender: UISwitch) {
        let media: AVMediaType = sender.tag == 1 ? .video : .audio
        let status = AVCaptureDevice.authorizationStatus(for: media)
        // Never display an app-local preference as if iOS had revoked access.
        sender.isOn = status == .authorized
        if status == .notDetermined {
            sender.isEnabled = false
            AVCaptureDevice.requestAccess(for: media) { [weak self] _ in
                DispatchQueue.main.async { self?.tableView.reloadData() }
            }
        } else {
            let alert = UIAlertController(title: NSLocalizedString("iOS permissions", comment: "alert title"), message: NSLocalizedString("Microphone and camera permissions are managed by iOS. Open Blabber's system settings to change them.", comment: "permissions explanation"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("Open Settings", comment: "button"), style: .default) { _ in
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            })
            alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: "button"), style: .cancel))
            present(alert, animated: true)
        }
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true);
        let setting = tree[indexPath.section][indexPath.row];
        switch setting {
        case .serverAnalysis:
            navigationController?.pushViewController(ServerAnalysisViewController(), animated: true)
        case .pepProfile:
            let accounts = AccountManager.getAccounts()
            if accounts.count == 1, let account = accounts.first {
                navigationController?.pushViewController(PEPProfileViewController(account: account), animated: true)
            } else {
                let picker = UIAlertController(title: NSLocalizedString("Account", comment: ""), message: nil, preferredStyle: .actionSheet)
                for account in accounts {
                    picker.addAction(UIAlertAction(title: account.stringValue, style: .default) { [weak self] _ in
                        self?.navigationController?.pushViewController(PEPProfileViewController(account: account), animated: true)
                    })
                }
                picker.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
                picker.popoverPresentationController?.sourceView = tableView
                picker.popoverPresentationController?.sourceRect = tableView.rectForRow(at: indexPath)
                present(picker, animated: true)
            }
        case .appearance:
            let controller = TablePickerViewController<Appearance>(style: .grouped, message: NSLocalizedString("Only changes Blabber. Your iPhone's appearance stays unchanged.", comment: "app theme explanation"), options: [.auto, .light, .dark], value: Settings.appearance)
            controller.sink(to: \.appearance, on: Settings)
            navigationController?.pushViewController(controller, animated: true)
        case .openpgpKeys:
            navigationController?.pushViewController(OpenPGPKeysViewController(), animated: true);
        case .messageEncryption:
            let controller = TablePickerViewController<ChatEncryption>(style: .grouped, message: NSLocalizedString("Select default conversation encryption", comment: "selection information"), options: [.openpgp, .openpgpLegacy, .omemo, .none], value: Settings.messageEncryption);
            controller.sink(to: \.messageEncryption, on: Settings)
            self.navigationController?.pushViewController(controller, animated: true);

        default:
            break;
        }
    }
    
    internal enum SettingsEnum {
        case recentsMessageLinesNo
        case messageDeliveryReceipts
        case linkPreviews
        case showSendButton
        case messageEncryption
        case media
        case openpgpKeys
        case microphonePermission
        case cameraPermission
        case appearance
        case pepProfile
        case omemoBlindTrust
        case publicKeyservers
        case serverAnalysis
    }
    
}
