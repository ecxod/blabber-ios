//
// AccountSettingsViewController.swift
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

class AccountSettingsViewController: UITableViewController {
    
    var account: BareJID!;
    
    @IBOutlet var avatarView: UIImageView!
    @IBOutlet var fullNameTextView: UILabel!
    @IBOutlet var companyTextView: UILabel!
    @IBOutlet var addressTextView: UILabel!
    
    @IBOutlet var enabledSwitch: UISwitch!
    @IBOutlet var nicknameLabel: UILabel!;
    @IBOutlet private var languageCell: UITableViewCell!
    @IBOutlet var pushNotificationsForAwaySwitch: UISwitch!
    
    @IBOutlet var archivingEnabledSwitch: UISwitch!;
    
    @IBOutlet var omemoFingerprint: UILabel!;
    @IBOutlet private var pgpFingerprint: UILabel!
    @IBOutlet private var otrFingerprint: UILabel!
    private let serverRemoval = AccountServerRemoval()
    private var removalInProgress = false
    private var pushRemovalCompleted = false
    private var previousModalLock = false
    private weak var serverRemovalAction: UIAlertAction?
    
    private var cancellables: Set<AnyCancellable> = [];
    
    override func viewDidLoad() {
        super.viewDidLoad();
        OMEMOIdentityTableViewCell.styleFingerprint(omemoFingerprint);
        OMEMOIdentityTableViewCell.styleFingerprint(pgpFingerprint)
        pgpFingerprint.accessibilityIdentifier = "account-openpgp-fingerprint"
        OMEMOIdentityTableViewCell.styleFingerprint(otrFingerprint)
        otrFingerprint.accessibilityIdentifier = "account-otr-fingerprint"
        tableView.contentInset = UIEdgeInsets(top: -1, left: 0, bottom: 0, right: 0);
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated);
        navigationItem.title = account.stringValue;
        languageCell.textLabel?.text = NSLocalizedString("App language", comment: "app language settings")
        let language = Bundle.main.preferredLocalizations.first(where: { $0 != "Base" }) ?? "en"
        languageCell.detailTextLabel?.text = Locale.current.localizedString(forLanguageCode: language) ?? language
        languageCell.accessibilityIdentifier = "accountAppLanguage"
        
        AccountManager.accountEventsPublisher.receive(on: DispatchQueue.main).sink(receiveValue: { [weak self] event in
            switch event {
            case .enabled(let account,_), .disabled(let account), .removed(let account):
                if self?.account == account.name {
                    self?.updateView();
                }
            }
        }).store(in: &cancellables);
        
        let config = AccountManager.getAccount(for: account);
        enabledSwitch.isOn = config?.active ?? false;
        nicknameLabel.text = config?.nickname;
        archivingEnabledSwitch.isOn = false;
        pushNotificationsForAwaySwitch.isOn = (config?.pushNotifications ?? false) && AccountSettings.pushNotificationsForAway(for: account);

        updateView();
        updatePGPFingerprint()
        updateOTRFingerprint()
        NotificationCenter.default.publisher(for: OTRService.changed).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateOTRFingerprint() }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: OpenPGPKeyStore.changed).receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.updatePGPFingerprint()
        }.store(in: &cancellables)
        
        DBVCardStore.instance.vcard(for: account, completionHandler: { vcard in
            DispatchQueue.main.async {
                self.update(vcard: vcard);
            }
        })

        //avatarView.sizeToFit();
        avatarView.layer.masksToBounds = true;
        avatarView.layer.cornerRadius = avatarView.frame.width / 2;
        
        AvatarManager.instance.avatarPublisher(for: .init(account: account, jid: account, mucNickname: nil)).avatarPublisher.receive(on: DispatchQueue.main).assign(to: \.image, on: avatarView).store(in: &cancellables);
        
        XmppService.instance.$connectedClients.map({ [weak self] clients in clients.first(where: { c in c.userBareJid == self?.account }) }).receive(on: DispatchQueue.main).sink(receiveValue: { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self?.updateView();
            }
        }).store(in: &cancellables);
        
        let localDeviceId = Int32(bitPattern: AccountSettings.omemoRegistrationId(for: self.account) ?? 0);
        if let omemoIdentity = DBOMEMOStore.instance.identities(forAccount: self.account, andName: self.account.stringValue).first(where: { (identity) -> Bool in
            return identity.address.deviceId == localDeviceId;
        }) {
            var fingerprint = String(omemoIdentity.fingerprint.dropFirst(2));
            var idx = fingerprint.startIndex;
            for _ in 0..<(fingerprint.count / 8) {
                idx = fingerprint.index(idx, offsetBy: 8);
                fingerprint.insert(" ", at: idx);
                idx = fingerprint.index(after: idx);
            }
            omemoFingerprint.text = fingerprint;
        } else {
            omemoFingerprint.text = NSLocalizedString("Key not generated!", comment: "no OMEMO key - not generated yet");
        }
    }
    
    override func viewDidAppear(_ animated: Bool) {
        //avatarView.sizeToFit();
        avatarView.layer.masksToBounds = true;
        avatarView.layer.cornerRadius = avatarView.frame.width / 2;
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        cancellables.removeAll();
        super.viewDidDisappear(animated);
    }

    
    private func updateOTRFingerprint() {
        guard let account = account else { return }
        otrFingerprint.text = OTRKeyStore.shared.fingerprint(account: account.stringValue).map(OTRWirePolicy.formattedFingerprint) ?? NSLocalizedString("No OTR identity yet. Tap to create one.", comment: "OTR identity")
    }

    private func updatePGPFingerprint() {
        guard let account = account else { return }
        if let fingerprint = OpenPGPKeyStore.shared.active(account: account.stringValue) {
            pgpFingerprint.text = stride(from: 0, to: fingerprint.count, by: 4).map { offset in
                let start = fingerprint.index(fingerprint.startIndex, offsetBy: offset)
                let end = fingerprint.index(start, offsetBy: min(4, fingerprint.count - offset))
                return String(fingerprint[start..<end]).uppercased()
            }.joined(separator: " ")
        } else {
            pgpFingerprint.text = NSLocalizedString("No active OpenPGP key", comment: "account PGP fingerprint")
        }
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 4 || indexPath.section == 5 { return UITableView.automaticDimension }
        return super.tableView(tableView, heightForRowAt: indexPath)
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = super.tableView(tableView, cellForRowAt: indexPath)
        if indexPath.section == 1 && indexPath.row == 4 {
            cell.textLabel?.text = NSLocalizedString("Presence", comment: "account status")
            cell.accessibilityIdentifier = "account-status"
        }
        if indexPath.section == 4 && indexPath.row == 1 {
            cell.accessibilityIdentifier = "account-openpgp-keys"
        }
        if indexPath.section == 5 {
            cell.textLabel?.text = NSLocalizedString(indexPath.row == 0 ? "Remove account from this phone" : "Delete account from server", comment: "account removal")
            cell.textLabel?.textColor = .systemRed
            cell.textLabel?.textAlignment = .natural
            cell.textLabel?.font = .preferredFont(forTextStyle: .body)
            cell.textLabel?.adjustsFontForContentSizeCategory = true
            cell.textLabel?.numberOfLines = 0
            cell.accessibilityIdentifier = indexPath.row == 0 ? "account-remove-from-phone" : "account-delete-from-server"
            let enabled = indexPath.row == 0 || serverRemoval.phase == .idle
            cell.isUserInteractionEnabled = enabled
            cell.contentView.alpha = enabled ? 1 : 0.5
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        if indexPath.row == 0 && indexPath.section == 1 {
            return nil;
        }
        return indexPath;
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false);
        if indexPath.section == 1 && indexPath.row == 4 {
            navigationController?.pushViewController(AccountStatusViewController(account: account), animated: true)
            return
        }
        if indexPath.section == 1 && indexPath.row == 3 {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            return
        }
        if indexPath.section == 1 && indexPath.row == 2 {
            let controller = UIAlertController(title: NSLocalizedString("Nickname", comment: "alert title"), message: NSLocalizedString("Enter default nickname to use in chats", comment: "alert body"), preferredStyle: .alert);
            controller.addTextField(configurationHandler: { textField in
                textField.text = AccountManager.getAccount(for: self.account)?.nickname ?? "";
            });
            controller.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "button label"), style: .default, handler: { _ in
                let nickname = controller.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines);
                if var account = AccountManager.getAccount(for: self.account) {
                    account.nickname = nickname;
                    try? AccountManager.save(account: account, reconnect: false);
                    self.nicknameLabel.text = account.nickname;
                }
            }))
            self.navigationController?.present(controller, animated: true, completion: nil);
        }
        if indexPath.section == 5 && indexPath.row == 0 {
            confirmPhoneRemoval()
        }
        if indexPath.section == 5 && indexPath.row == 1 {
            confirmServerRemoval()
        }
        if indexPath.section == 4 && indexPath.row == 1 {
            navigationController?.pushViewController(OpenPGPKeysViewController(account: account), animated: true)
        }
        if indexPath.section == 4 && indexPath.row == 2 {
            navigationController?.pushViewController(OTRSessionViewController(account: account), animated: true)
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 {
            return nil;
        }
        if section == 5 { return NSLocalizedString("Remove account", comment: "account removal section") }
        return super.tableView(tableView, titleForHeaderInSection: section);
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1 {
            return NSLocalizedString("App language opens Blabber's iOS settings. Choose Language there. This applies to every account in Blabber on this iPhone, independently of the phone's language and the keyboard language in each chat.", comment: "native per-app language settings")
        }
        if section == 5 { return NSLocalizedString("Deleting the account from the server affects all devices.", comment: "account removal scope") }
        return super.tableView(tableView, titleForFooterInSection: section)
    }
    
    override func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        if section == 0 {
            return 1.0;
        }
        return super.tableView(tableView, heightForHeaderInSection: section);
    }
    
    func updateView() {
        let client = XmppService.instance.getClient(for: account);
        if let pushModule = client?.module(.push) as? SiskinPushNotificationsModule {
            pushNotificationsForAwaySwitch.isEnabled = pushModule.isEnabled && pushModule.isSupported(extension: TigasePushNotificationsModule.PushForAway.self);
        } else {
            pushNotificationsForAwaySwitch.isEnabled = false;
        }
        
        archivingEnabledSwitch.isEnabled = false;
        
        if let mamModule = client?.module(.mam), mamModule.isAvailable {
            mamModule.retrieveSettings(completionHandler: { result in
                switch result {
                case .success(let settings):
                    DispatchQueue.main.async {
                        self.archivingEnabledSwitch.isEnabled = true;
                        self.archivingEnabledSwitch.isOn = settings.defaultValue == .always;
                    }
                case .failure(_):
                    DispatchQueue.main.async {
                        self.archivingEnabledSwitch.isOn = false;
                        self.archivingEnabledSwitch.isEnabled = false;
                    }
                }
            })
        }
    }
            
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        guard segue.identifier != nil else {
            return;
        }
        switch segue.identifier! {
        case "AccountQRCodeController":
            let destination = segue.destination as! AccountQRCodeController;
            destination.account = account;
        case "EditAccountSegue":
            let destination = segue.destination as! AddAccountController;
            destination.account = account.stringValue;
        case "EditAccountVCardSegue":
            let destination = segue.destination as! VCardEditViewController;
            destination.client = XmppService.instance.getClient(for: account);
        case "ManageOMEMOFingerprints":
            let destination = segue.destination as! OMEMOFingerprintsController;
            destination.account = account;
        default:
            break;
        }
    }
        
    @IBAction func enabledSwitchChangedValue(_ sender: AnyObject) {
        let newState = enabledSwitch.isOn;
        let account = self.account!;
        AccountSettings.lastError(for: account, value: nil);
        
        if newState {
            if var config = AccountManager.getAccount(for: account) {
                config.active = newState
                AccountSettings.lastError(for: account, value: nil);
                try? AccountManager.save(account: config);
            }
        } else {
            if let client = XmppService.instance.getClient(for: account), client.isConnected, let pushModule = client.module(.push) as? SiskinPushNotificationsModule, pushModule.isEnabled {
                self.enabledSwitch.isEnabled = false;
                pushModule.unregisterDeviceAndDisable(completionHandler: { result in
                    if var config = AccountManager.getAccount(for: account) {
                        config.active = newState;
                        AccountSettings.lastError(for: account, value: nil);
                        try? AccountManager.save(account: config);
                    }
                    self.enabledSwitch.isEnabled = true;
                })
            } else {
                if var config = AccountManager.getAccount(for: account) {
                    config.active = enabledSwitch.isOn;
                    AccountSettings.lastError(for: account, value: nil);
                    try? AccountManager.save(account: config);
                }
            }
        }
    }
    
    @IBAction func pushNotificationsForAwaySwitchChangedValue(_ sender: Any) {
        AccountSettings.pushNotificationsForAway(for: account, value: self.pushNotificationsForAwaySwitch.isOn);

        guard let pushModule = XmppService.instance.getClient(for: account)?.module(.push) as? SiskinPushNotificationsModule else {
            return;
        }
        
        guard let pushSettings = pushModule.pushSettings else {
            return;
        }
        pushModule.reenable(pushSettings: pushSettings, completionHandler: { (result) in
            switch result {
            case .success(_):
                DispatchQueue.main.async {
                    guard self.pushNotificationsForAwaySwitch.isOn else {
                        return;
                    }
                }
            case .failure(_):
                DispatchQueue.main.async {
                    self.pushNotificationsForAwaySwitch.isOn = !self.pushNotificationsForAwaySwitch.isOn;
                    AccountSettings.pushNotificationsForAway(for: self.account, value: self.pushNotificationsForAwaySwitch.isOn);
                }
            }
        });
    }
        
    @IBAction func archivingSwitchChangedValue(_ sender: Any) {
        if let mamModule = XmppService.instance.getClient(for: account)?.module(.mam){
            let defValue = archivingEnabledSwitch.isOn ? MessageArchiveManagementModule.DefaultValue.always : MessageArchiveManagementModule.DefaultValue.never;
            mamModule.retrieveSettings(completionHandler: { result in
                switch result {
                case .success(let oldSettings):
                    var newSettings = oldSettings;
                    newSettings.defaultValue = defValue;
                    mamModule.updateSettings(settings: newSettings, completionHandler: { result in
                        switch result {
                        case .success(let newSettings):
                            DispatchQueue.main.async {
                                self.archivingEnabledSwitch.isOn = newSettings.defaultValue == .always;
                            }
                        case .failure(_):
                            DispatchQueue.main.async {
                                self.archivingEnabledSwitch.isOn = oldSettings.defaultValue == .always;
                            }
                        }
                    });
                case .failure(_):
                    DispatchQueue.main.async {
                        self.archivingEnabledSwitch.isOn = !self.archivingEnabledSwitch.isOn;
                    }
                }
            });
        }
    }
        
    func update(vcard: VCard?) {
        if let fn = vcard?.fn {
            fullNameTextView.text = fn;
        } else if let surname = vcard?.surname, let given = vcard?.givenName {
            fullNameTextView.text = "\(given) \(surname)";
        } else {
            fullNameTextView.text = account.stringValue;
        }
        
        let company = vcard?.organizations.first?.name;
        let role = vcard?.role;
        if role != nil && company != nil {
            companyTextView.text = "\(role!) at \(company!)";
            companyTextView.isHidden = false;
        } else if company != nil {
            companyTextView.text = company;
            companyTextView.isHidden = false;
        } else if role != nil {
            companyTextView.text = role;
            companyTextView.isHidden = false;
        } else {
            companyTextView.isHidden = true;
        }
        
        let addresses = vcard?.addresses.filter { (addr) -> Bool in
            return !addr.isEmpty;
        };
        
        if let address = addresses?.first {
            var tmp = [String]();
            if address.street != nil {
                tmp.append(address.street!);
            }
            if address.locality != nil {
                tmp.append(address.locality!);
            }
            if address.country != nil {
                tmp.append(address.country!);
            }
            addressTextView.text = tmp.joined(separator: ", ");
        } else {
            addressTextView.text = nil;
        }
    }
    
    private func confirmPhoneRemoval() {
        guard let account = account, !removalInProgress else { return }
        let alert = UIAlertController(title: NSLocalizedString("Remove account from this phone", comment: "account removal"),
                                      message: NSLocalizedString("The account remains on the server and can still be used on your other devices.", comment: "phone removal scope"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Remove from this phone", comment: "account removal"), style: .destructive) { [weak self] _ in
            self?.removeFromPhone(account: account)
        })
        present(alert, animated: true)
    }

    private func confirmServerRemoval() {
        guard let account = account, !removalInProgress, serverRemoval.phase == .idle else { return }
        guard XmppService.instance.getClient(for: account)?.isConnected == true else {
            showRemovalError(NSLocalizedString("Connect this account before deleting it from the server.", comment: "account removal offline")); return
        }
        let warning = String.localizedStringWithFormat(NSLocalizedString("This permanently deletes the account from the server and affects all devices. Stored data will be lost. This cannot be undone.\n\nType the complete account JID to confirm:\n%@", comment: "danger zone confirmation"), account.stringValue)
        let alert = UIAlertController(title: NSLocalizedString("Danger zone", comment: "account removal"), message: warning, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = account.stringValue
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.keyboardType = .emailAddress
            field.accessibilityIdentifier = "account-server-removal-jid"
            field.accessibilityLabel = NSLocalizedString("Type the complete account JID", comment: "account removal confirmation input")
            field.addTarget(self, action: #selector(self.removalConfirmationChanged(_:)), for: .editingChanged)
        }
        let delete = UIAlertAction(title: NSLocalizedString("Delete permanently", comment: "account removal"), style: .destructive) { [weak self, weak alert] _ in
            self?.removeFromServer(account: account, confirmation: alert?.textFields?.first?.text ?? "")
        }
        delete.isEnabled = false
        serverRemovalAction = delete
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(delete)
        present(alert, animated: true)
    }

    @objc private func removalConfirmationChanged(_ field: UITextField) {
        guard let account = account else { serverRemovalAction?.isEnabled = false; return }
        serverRemovalAction?.isEnabled = AccountServerRemoval.confirmationMatches(field.text ?? "", account: account.stringValue)
    }

    private func removeFromServer(account: BareJID, confirmation: String) {
        guard self.account == account, !removalInProgress else { return }
        setRemovalBusy(true)
        serverRemoval.delete(account: account.stringValue, confirmation: confirmation, fromServer: { completion in
            guard let client = XmppService.instance.getClient(for: account), client.userBareJid == account, client.isConnected else {
                completion(.failure(XMPPError.service_unavailable())); return
            }
            let pushSettings = AccountManager.getAccount(for: account)?.pushSettings
            let registration = client.moduleOrNil(.inBandRegistration) ?? client.modulesManager.register(InBandRegistrationModule())
            registration.unregister(completionHander: { result in
                DispatchQueue.main.async {
                    switch result {
                    case .success:
                        // The server has already deleted the account. Gateway cleanup
                        // needs no account login and must not repeat server deletion.
                        if let push = pushSettings {
                            PushEventHandler.unregisterDevice(from: push.jid.bareJid, account: account, deviceId: push.deviceId, completionHandler: { _ in })
                        }
                        completion(.success(()))
                    case .failure(let error): completion(.failure(error))
                    }
                }
            })
        }, fromPhone: {
            try AccountManager.deleteAccount(for: account)
        }, completion: { [self] result in
            setRemovalBusy(false)
            switch result {
            case .success: navigationController?.popViewController(animated: true)
            case .failure(.server):
                showRemovalError(NSLocalizedString("Server deletion could not be confirmed. The account has been kept on this phone. Check the server before trying again.", comment: "account removal failure"))
            case .failure(.phone):
                showRemovalError(NSLocalizedString("The server confirmed deletion, but the account could not be removed from this phone. Use Remove account from this phone to finish local removal.", comment: "account removal local failure"))
            case .failure(.confirmationMismatch):
                showRemovalError(NSLocalizedString("The JID did not match. No deletion request was sent.", comment: "account removal confirmation failure"))
            case .failure(.alreadyStarted): break
            }
        })
    }

    private func removeFromPhone(account: BareJID) {
        guard !removalInProgress else { return }
        setRemovalBusy(true)
        let finish: (Result<Void, Error>) -> Void = { [self] result in
            DispatchQueue.main.async {
                do {
                    try result.get()
                    self.pushRemovalCompleted = true
                    try AccountManager.deleteAccount(for: account)
                    self.setRemovalBusy(false)
                    self.navigationController?.popViewController(animated: true)
                } catch {
                    self.setRemovalBusy(false)
                    self.showRemovalError(NSLocalizedString("The account could not be removed from this phone. It is still listed on this phone. Please try again later.", comment: "phone removal failure"))
                }
            }
        }
        if pushRemovalCompleted || serverRemoval.phase == .serverDeleted { finish(.success(())); return }
        guard let push = AccountManager.getAccount(for: account)?.pushSettings else { finish(.success(())); return }
        let removeFromGateway = {
            PushEventHandler.unregisterDevice(from: push.jid.bareJid, account: account, deviceId: push.deviceId) { result in
                finish(result.mapError { $0 as Error })
            }
        }
        if let client = XmppService.instance.getClient(for: account), client.isConnected,
           let pushModule = client.moduleOrNil(.push) as? SiskinPushNotificationsModule {
            pushModule.unregisterDeviceAndDisable { result in
                switch result {
                case .success: finish(.success(()))
                case .failure: removeFromGateway()
                }
            }
        } else { removeFromGateway() }
    }

    private func setRemovalBusy(_ busy: Bool) {
        if busy { previousModalLock = navigationController?.isModalInPresentation ?? false }
        removalInProgress = busy
        tableView.isUserInteractionEnabled = !busy
        navigationItem.setHidesBackButton(busy, animated: true)
        navigationController?.isModalInPresentation = busy || previousModalLock
        if busy {
            let activity = UIActivityIndicatorView(style: .medium)
            activity.startAnimating()
            navigationItem.rightBarButtonItem = UIBarButtonItem(customView: activity)
        } else {
            navigationItem.rightBarButtonItem = nil
            tableView.reloadData()
        }
    }

    private func showRemovalError(_ message: String) {
        let alert = UIAlertController(title: NSLocalizedString("Account removal", comment: ""), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }

}
