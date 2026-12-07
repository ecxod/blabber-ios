//
// ContactViewController.swift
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
import MartinOMEMO

/// Shared full-screen viewer for contact and group profile pictures.
final class ProfileAvatarViewController: UIViewController {
    private let image: UIImage

    init(image: UIImage) {
        self.image = image
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError("Use init(image:)") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let picture = UIImageView(image: image)
        picture.frame = view.bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        picture.contentMode = .scaleAspectFit
        picture.isUserInteractionEnabled = true
        picture.isAccessibilityElement = true
        picture.accessibilityIdentifier = "contact-profile-picture-expanded"
        picture.accessibilityLabel = NSLocalizedString("Close profile picture", comment: "contact avatar action")
        picture.accessibilityTraits = [.image, .button]
        picture.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(closePicture)))
        view.addSubview(picture)

        let close = UIButton(type: .system)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.tintColor = .white
        BlabberIconStyle.configure(close, pointSize: 24)
        close.setImage(BlabberIconStyle.image(systemName: "xmark"), for: .normal)
        close.accessibilityLabel = picture.accessibilityLabel
        close.addTarget(self, action: #selector(closePicture), for: .touchUpInside)
        view.addSubview(close)
        NSLayoutConstraint.activate([
            close.widthAnchor.constraint(equalToConstant: 44),
            close.heightAnchor.constraint(equalToConstant: 44),
            close.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            close.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8)
        ])
    }

    @objc private func closePicture() { dismiss(animated: true) }

    override func accessibilityPerformEscape() -> Bool {
        closePicture()
        return true
    }
}

/// A contact's identities only. Unlike account key management this screen must
/// never remove device IDs from our own PEP device list.
private final class ContactOMEMOPropertiesController: UITableViewController {
    private let account: BareJID
    private let contact: BareJID
    private var identities: [Identity] = []
    init(account: BareJID, contact: BareJID) {
        self.account = account; self.contact = contact
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("Use init(account:contact:)") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("OMEMO properties", comment: "contact encryption properties")
        tableView.accessibilityIdentifier = "contactOMEMOPropertiesList"
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 120
        tableView.register(OMEMOIdentityTableViewCell.self, forCellReuseIdentifier: "ContactOMEMOIdentity")
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
        reloadIdentities()
    }
    private func reloadIdentities() {
        identities = DBOMEMOStore.instance.identities(forAccount: account, andName: contact.stringValue)
            .sorted { $0.address.deviceId < $1.address.deviceId }
        tableView.reloadData()
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { identities.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { contact.stringValue }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        identities.isEmpty ? NSLocalizedString("No OMEMO device keys are known for this contact yet.", comment: "empty contact identities") : nil
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let identity = identities[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "ContactOMEMOIdentity", for: indexPath) as! OMEMOIdentityTableViewCell
        cell.deviceLabel?.text = String.localizedStringWithFormat(NSLocalizedString("Device: %@", comment: "label for omemo device id"), "\(identity.address.deviceId)")
        let value = String(identity.fingerprint.dropFirst(2))
        cell.identityLabel.text = stride(from: 0, to: value.count, by: 8).map { offset in
            String(value.dropFirst(offset).prefix(8))
        }.joined(separator: " ")
        cell.trustSwitch.isEnabled = identity.status.isActive
        cell.trustSwitch.isOn = OMEMOTrustPolicy.accepts(status: identity.status.rawValue)
        cell.trustSwitch.accessibilityLabel = cell.deviceLabel?.text
        cell.valueChangedListener = { [weak self] toggle in
            guard let self = self else { return }
            let saved = DBOMEMOStore.instance.setStatus(identity.status.toTrust(toggle.isOn ? .trusted : .compromised), forIdentity: identity.address, andAccount: self.account)
            self.reloadIdentities()
            if !saved {
                let alert = UIAlertController(title: self.title, message: NSLocalizedString("The key trust setting could not be saved.", comment: "contact identity save error"), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default)); self.present(alert, animated: true)
            }
        }
        return cell
    }
}

class ContactViewController: UITableViewController {
    
    var account: BareJID!;
    var jid: BareJID!;
    var vcard: VCard? {
        didSet {
            self.reloadData();
        }
    }
    
    var chat: Chat?;
    
    var addresses: [VCard.Address] {
        return vcard?.addresses ?? [];
    }
    var phones: [VCard.Telephone] {
        return vcard?.telephones ?? [];
    }
    var emails: [VCard.Email] {
        return vcard?.emails ?? [];
    }
    
    
    fileprivate var sections: [Sections] = [.basic];
    
    override func viewDidLoad() {
        super.viewDidLoad();
        tableView.rowHeight = UITableView.automaticDimension;
        tableView.estimatedRowHeight = 110;

        DBVCardStore.instance.vcard(for: jid, completionHandler: { vcard in
            if vcard == nil {
                self.refreshVCard();
            } else {
                DispatchQueue.main.async {
                    self.vcard = vcard;
                }
            }
        })
        tableView.contentInset = UIEdgeInsets(top: -1, left: 0, bottom: 0, right: 0);
        reloadData();
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }

    @IBAction func doneClicked(_ sender: UIBarButtonItem) {
        self.dismiss(animated: true, completion: nil);
    }
    
    @IBAction func refreshVCard(_ sender: UIBarButtonItem) {
        refreshVCard();
    }
    
    func refreshVCard() {
        DispatchQueue.global(qos: .background).async() {
            VCardManager.instance.refreshVCard(for: self.jid, on: self.account, completionHandler: { result in
                switch result {
                case .success(let vcard):
                    DispatchQueue.main.async {
                        self.vcard = vcard;
                    }
                case .failure(_):
                    break;
                }
            })
        }
    }
    
    func reloadData() {
        var sections: [Sections] = [.basic];
        if chat != nil {
            if chat?.isSelfChat != true { sections.append(.settings) };
            sections.append(.attachments);
            sections.append(.encryption);
        }
        if phones.count > 0 {
            sections.append(.phones);
        }
        if emails.count > 0 {
            sections.append(.emails);
        }
        if addresses.count > 0 {
            sections.append(.addresses);
        }
        self.sections = sections;
        tableView.reloadData();
    }
    
    // MARK: - Table view data source

    override func numberOfSections(in: UITableView) -> Int {
        return sections.count;
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection sectionNo: Int) -> Int {
        switch sections[sectionNo] {
        case .basic:
            return 1;
        case .settings:
            return 2;
        case .attachments:
            return 1;
        case .encryption:
            return 2;
        case .phones:
            return phones.count;
        case .emails:
            return emails.count;
        case .addresses:
            return addresses.count;
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection sectionNo: Int) -> String? {
        return sections[sectionNo].label;
    }
    
    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        if section == 0 {
            return 1.0;
        }
        return super.tableView(tableView, heightForHeaderInSection: section);
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return "";
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch sections[indexPath.section] {
        case .basic:
            let cell = tableView.dequeueReusableCell(withIdentifier: "BasicInfoCell", for: indexPath) as! ContactBasicTableViewCell;
        
            cell.account = account;
            cell.jid = jid;
            cell.vcard = vcard;
            let exists = DBRosterStore.instance.item(for: account, jid: JID(jid)) != nil
            cell.nameView.accessibilityHint = NSLocalizedString(exists ? "Edit contact" : "Add contact", comment: "roster contact action")
            cell.onAvatarTap = { [weak self] image in
                guard let self = self, self.presentedViewController == nil else { return }
                self.present(ProfileAvatarViewController(image: image), animated: true)
            }
            cell.onNameTap = { [weak self] in self?.editRosterContact() }
        
            return cell;
        case .settings:
            switch SettingsOptions(rawValue: indexPath.row)! {
            case .mute:
                let cell = tableView.dequeueReusableCell(withIdentifier: "MuteContactCell", for: indexPath);
                let btn = UISwitch(frame: .zero);
                btn.isOn = (chat?.options.notifications ?? .always == .none);
                btn.isEnabled = chat != nil;
                btn.addTarget(self, action: #selector(muteContactChanged), for: .valueChanged);
                cell.accessoryView = btn;
                return cell;
            case .block:
                let cell = tableView.dequeueReusableCell(withIdentifier: "BlockContactCell", for: indexPath);
                let btn = UISwitch(frame: .zero);
                if let blockingModule = XmppService.instance.getClient(for: account)?.module(.blockingCommand), blockingModule.isAvailable {
                    btn.isOn = (blockingModule.blockedJids?.contains(JID(jid)) ?? false) || (blockingModule.blockedJids?.contains(JID(jid.domain)) ?? false);
                    btn.isEnabled = true;
                } else {
                    btn.isOn = false;
                    btn.isEnabled = false;
                }
                btn.addTarget(self, action: #selector(blockContactChanged), for: .valueChanged);
                cell.accessoryView = btn;
                return cell;
            }
        case .attachments:
            let cell = tableView.dequeueReusableCell(withIdentifier: "AttachmentsCell", for: indexPath);
            return cell;
        case .encryption:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = NSLocalizedString(indexPath.row == 0 ? "PGP properties" : "OMEMO properties", comment: "contact encryption properties")
            cell.accessibilityIdentifier = indexPath.row == 0 ? "contactPGPProperties" : "contactOMEMOProperties"
            cell.accessoryType = .disclosureIndicator
            return cell
        case .phones:
            let cell = tableView.dequeueReusableCell(withIdentifier: "ContactFormCell", for: indexPath) as! ContactFormTableViewCell;
            let phone = phones[indexPath.row];
            let type = getVCardEntryTypeLabel(for: phone.types.first ?? VCard.EntryType.home);
            
            cell.typeView.text = type;
            cell.labelView.text = phone.number?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines);
            
            return cell;
        case .emails:
            let cell = tableView.dequeueReusableCell(withIdentifier: "ContactFormCell", for: indexPath) as! ContactFormTableViewCell;
            let email = emails[indexPath.row];
            let type = getVCardEntryTypeLabel(for: email.types.first ?? VCard.EntryType.home);
            
            cell.typeView.text = type;
            cell.labelView.text = email.address?.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines);
            
            return cell;
        case .addresses:
            let cell = tableView.dequeueReusableCell(withIdentifier: "AddressCell", for: indexPath ) as! ContactFormTableViewCell;
            let address = addresses[indexPath.row];
            let type = getVCardEntryTypeLabel(for: address.types.first ?? VCard.EntryType.home);
            
            cell.typeView.text = type;
            
            var text = "";
            var start = true;
            if let street = address.street {
                text += street;
                start = false;
            }
            if let code = address.postalCode {
                if !start {
                    text += "\n";
                }
                text += code + " ";
                start = false;
            }
            if let locality = address.locality {
                if !start && address.postalCode == nil {
                    text += "\n";
                }
                text += locality;
                start = false;
            }
            if let country = address.country {
                if !start {
                    text += "\n";
                }
                text += country;
                start = false;
            }
            
            cell.labelView.text = text;
            
            return cell;
//        default:
//            let cell = tableView.dequeueReusableCell(withIdentifier: "ContactFormCell", for: indexPath as IndexPath) as! ContactFormTableViewCell;
//            return cell;
        }
    }

    private func editRosterContact() {
        guard presentedViewController == nil else { return }
        let navigation = UIStoryboard(name: "Main", bundle: nil).instantiateViewController(withIdentifier: "RosterItemEditNavigationController") as! UINavigationController
        let editor = navigation.visibleViewController as! RosterItemEditViewController
        editor.account = account
        editor.jid = JID(jid)
        let exists = DBRosterStore.instance.item(for: account, jid: JID(jid)) != nil
        editor.title = NSLocalizedString(exists ? "Edit contact" : "Add contact", comment: "roster contact action")
        if !exists {
            editor.loadViewIfNeeded()
            let header = tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? ContactBasicTableViewCell
            let name = header?.nameView.text
            editor.nameTextField.text = name == jid.stringValue ? nil : name
        }
        navigation.modalPresentationStyle = .formSheet
        present(navigation, animated: true)
    }

    override func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        if indexPath.section == 0 {
            return nil;
        }
        return indexPath;
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath as IndexPath, animated: true)
        switch sections[indexPath.section] {
        case .basic:
            return;
        case .settings:
            return;
        case .attachments:
            return;
        case .encryption:
            if indexPath.row == 0 {
                let controller = OpenPGPKeysViewController(account: account, contact: jid)
                controller.screenTitle = NSLocalizedString("PGP properties", comment: "contact encryption properties")
                navigationController?.pushViewController(controller, animated: true)
            } else {
                navigationController?.pushViewController(ContactOMEMOPropertiesController(account: account, contact: jid), animated: true)
            }
        case .phones:
            if let url = URL(string: "tel:" + phones[indexPath.row].number!) {
                UIApplication.shared.open(url);
            }
        case .emails:
            if let url = URL(string: "mailto:" + emails[indexPath.row].address!) {
                UIApplication.shared.open(url);
            }
        case .addresses:
            let address = addresses[indexPath.row];
            var parts = [String]();
            if let street = address.street {
                parts.append(street);
            }
            if let locality = address.locality {
                parts.append(locality);
            }
            if let country = address.country {
                parts.append(country);
            }
            let query = parts.joined(separator: ",").addingPercentEncoding(withAllowedCharacters: .urlHostAllowed)!;
            if let url = URL(string: "http://maps.apple.com/?q=" + query) {
                UIApplication.shared.open(url);
            }
        }
    }
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if segue.identifier == "chatShowAttachments" {
            if let attachmentsController = segue.destination as? ChatAttachmentsController {
                attachmentsController.conversation = self.chat;
            }
        }
    }
    
    func getVCardEntryTypeLabel(for type: VCard.EntryType) -> String? {
        switch type {
        case .home:
            return NSLocalizedString("Home", comment: "address type");
        case .work:
            return NSLocalizedString("Work", comment: "address type");
        }
    }
    
    @objc func blockContactChanged(_ sender: UISwitch) {
        guard let blockingModule = XmppService.instance.getClient(for: account)?.module(.blockingCommand) else {
            sender.isOn = !sender.isOn;
            return;
        }

        let jid = JID(self.jid!);
        let account = self.account!;
        if sender.isOn {
            if DBRosterStore.instance.item(for: account, jid: jid) == nil {
                InvitationManager.instance.rejectPresenceSubscription(for: account, from: jid);
            }
            blockingModule.block(jids: [jid], completionHandler: { [weak sender] result in
                switch result {
                case .failure(_):
                    sender?.isOn = false;
                case .success(_):
                    break;
                }
            })
        } else {
            if blockingModule.blockedJids?.contains(JID(jid.domain)) ?? false {
                let alert = UIAlertController(title: NSLocalizedString("Server is blocked", comment: "alert title - unblock communication with server"), message: String.localizedStringWithFormat(NSLocalizedString("All communication with users from %@ is blocked. Do you wish to unblock communication with this server?", comment: "alert message - unblock communication with server"), jid.domain), preferredStyle: .alert);
                alert.addAction(UIAlertAction(title: NSLocalizedString("Unblock", comment: "unblock server"), style: .default, handler: { _ in
                    blockingModule.unblock(jids: [JID(jid.domain), jid], completionHandler: { [weak sender] result in
                        switch result {
                        case .failure(_):
                            sender?.isOn = true;
                        default:
                            break;
                        }
                    })
                }))
                alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: "cancel operation"), style: .cancel, handler: { [weak sender] _ in
                    sender?.isOn = true;
                }))
                self.present(alert, animated: true);
            } else {
                blockingModule.unblock(jids: [jid], completionHandler: { [weak sender] result in
                    switch result {
                    case .failure(_):
                        sender?.isOn = true;
                    default:
                        break;
                    }
                })
            }
        }
    }
    
    @objc func muteContactChanged(_ sender: UISwitch) {
        guard let account = self.account else {
            sender.isOn = !sender.isOn;
            return;
        }
        let newValue = sender.isOn;
        chat?.updateOptions({ (options) in
            options.notifications = newValue ? .none : .always;
        }, completionHandler: {
            if let pushModule = XmppService.instance.getClient(for: account)?.module(.push) as? SiskinPushNotificationsModule, let pushSettings = pushModule.pushSettings {
                pushModule.reenable(pushSettings: pushSettings, completionHandler: { result in
                    switch result {
                    case .success(_):
                        break;
                    case .failure(_):
                        AccountSettings.pushHash(for: account, value: 0);
                    }
                });
            }
        });
    }
    /*
    // MARK: - Navigation

    // In a storyboard-based application, you will often want to do a little preparation before navigation
    override func prepareForSegue(segue: UIStoryboardSegue, sender: AnyObject?) {
        // Get the new view controller using segue.destinationViewController.
        // Pass the selected object to the new view controller.
    }
    */

    enum Sections {
        case basic
        case settings
        case attachments
        case encryption
        case phones
        case emails
        case addresses
        
        var label: String {
            switch self {
            case .basic:
                return "";
            case .settings:
                return NSLocalizedString("Settings", comment: "contact details section");
            case .attachments:
                return "";
            case .encryption:
                return NSLocalizedString("Encryption", comment: "contact details section");
            case .phones:
                return NSLocalizedString("Phones", comment: "contact details section");
            case .emails:
                return NSLocalizedString("Emails", comment: "contact details section");
            case .addresses:
                return NSLocalizedString("Addresses", comment: "contact details section");
            }
        }
    }
    
    enum SettingsOptions: Int {
        case mute = 0
        case block = 1
    }
    
}
