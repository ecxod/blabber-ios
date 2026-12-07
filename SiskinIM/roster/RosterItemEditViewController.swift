//
// RosterItemEditViewController.swift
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

class RosterItemEditViewController: UITableViewController, UIPickerViewDataSource, UIPickerViewDelegate {

    @IBOutlet var accountTextField: UITextField!
    @IBOutlet var jidTextField: UITextField!
    @IBOutlet var nameTextField: UITextField!
    @IBOutlet var sendPresenceUpdatesSwitch: UISwitch!
    @IBOutlet var receivePresenceUpdatesSwitch: UISwitch!
    
    var account:BareJID?;
    var jid:JID?;
    var preauth: String?;
    private let privateDetailsFooter = UIView()
    
    override func viewDidLoad() {
        super.viewDidLoad()

        // Do any additional setup after loading the view
        let accountPicker = UIPickerView();
        accountPicker.dataSource = self;
        accountPicker.delegate = self;
        self.accountTextField.inputView = accountPicker;
//        self.accountTextField.addTarget(self, action: #selector(RosterItemEditViewController.textFieldDidChange), for: UIControlEvents.editingChanged);
//        self.jidTextField.addTarget(self, action: #selector(RosterItemEditViewController.textFieldDidChange), for: UIControlEvents.editingChanged);
        self.jidTextField.text = jid?.stringValue;
        self.accountTextField.text = account?.stringValue;
        self.sendPresenceUpdatesSwitch.isOn = true;
        self.receivePresenceUpdatesSwitch.isOn = true;//Settings.AutoSubscribeOnAcceptedSubscriptionRequest.getBool();
        if let account = account, let jid = jid {
            self.jidTextField.isEnabled = false;
            self.accountTextField.isEnabled = false;

            if let rosterItem = DBRosterStore.instance.item(for: account, jid: jid) {
                self.nameTextField.text = rosterItem.name;
                self.sendPresenceUpdatesSwitch.isOn = rosterItem.subscription.isFrom;
                self.receivePresenceUpdatesSwitch.isOn = rosterItem.subscription.isTo;
            }
        } else {
            if account == nil && !AccountManager.getAccounts().isEmpty {
                self.account = AccountManager.getAccounts().first;
                self.accountTextField.text = account?.stringValue;
            }
            self.nameTextField.text = nil;
        }
        setupPrivateDetailsButton()
    }

    private func setupPrivateDetailsButton() {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(NSLocalizedString("Personal contact details", comment: "private contact editor"), for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.textAlignment = .center
        button.accessibilityIdentifier = "edit-private-contact-details"
        button.addTarget(self, action: #selector(editPrivateDetails), for: .touchUpInside)
        privateDetailsFooter.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: privateDetailsFooter.leadingAnchor, constant: 20),
            button.trailingAnchor.constraint(equalTo: privateDetailsFooter.trailingAnchor, constant: -20),
            button.topAnchor.constraint(equalTo: privateDetailsFooter.topAnchor, constant: 12),
            button.bottomAnchor.constraint(equalTo: privateDetailsFooter.bottomAnchor, constant: -12),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 52)
        ])
        privateDetailsFooter.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 76)
        tableView.tableFooterView = privateDetailsFooter
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = privateDetailsFooter.systemLayoutSizeFitting(CGSize(width: tableView.bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        if privateDetailsFooter.frame.width != tableView.bounds.width || privateDetailsFooter.frame.height != ceil(size.height) {
            privateDetailsFooter.frame.size = CGSize(width: tableView.bounds.width, height: ceil(size.height))
            tableView.tableFooterView = privateDetailsFooter
        }
    }

    @objc private func editPrivateDetails() {
        guard let account = BareJID(accountTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines)), !account.stringValue.isEmpty else {
            blinkError(accountTextField)
            return
        }
        guard let jid = JID(jidTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines)), !jid.stringValue.isEmpty else {
            blinkError(jidTextField)
            return
        }
        guard let client = XmppService.instance.getClient(for: account), client.isConnected else {
            let alert = UIAlertController(title: NSLocalizedString("Personal contact details", comment: ""), message: NSLocalizedString("Connect your account before editing personal contact details.", comment: "private contact requires connection"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
            present(alert, animated: true)
            return
        }
        navigationController?.pushViewController(PrivateContactDetailsViewController(client: client, jid: jid.bareJid), animated: true)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }
    
//    func textFieldDidChange(_ textField: UITextField) {
//        if textField.text?.isEmpty != false {
//            textField.superview?.backgroundColor = UIColor.red;
////            textField.layer.borderColor = UIColor.red.cgColor;
////            textField.layer.borderWidth = 1;
//        } else {
////            textField.layer.borderColor = UIColor(white: 1, alpha: 1).cgColor;
////            textField.layer.borderWidth = 0;
//            textField.superview?.backgroundColor = UIColor.white;
//        }
//    }

    @IBAction func saveBtnClicked(_ sender: UIBarButtonItem) {
        saveChanges()
    }
    
    @IBAction func cancelBtnClicked(_ sender: UIBarButtonItem) {
        dismissView();
    }
    
    func dismissView() {
        self.dismiss(animated: true, completion: nil);
    }
    
    func blinkError(_ field: UITextField) {
        let backgroundColor = field.superview?.backgroundColor;
        UIView.animate(withDuration: 0.5, animations: {
            //cell.backgroundColor = UIColor(red: 1.0, green: 0.5, blue: 0.5, alpha: 1);
            field.superview?.backgroundColor = UIColor(hue: 0, saturation: 0.7, brightness: 0.8, alpha: 1)
        }, completion: {(b) in
            UIView.animate(withDuration: 0.5) {
                field.superview?.backgroundColor = backgroundColor;
            }
        });
    }
    
    func saveChanges() {
        var fieldsWithErrors: [UITextField] = [];
        if JID((jidTextField.text?.isEmpty ?? true) ? nil : jidTextField.text) == nil {
            fieldsWithErrors.append(jidTextField);
        }
        if BareJID((accountTextField.text?.isEmpty ?? true) ? nil : accountTextField.text) == nil {
            fieldsWithErrors.append(accountTextField);
        }
        guard fieldsWithErrors.isEmpty else {
            fieldsWithErrors.forEach(self.blinkError(_:));
            return;
        }
        jid = JID(jidTextField.text!);
        account = BareJID(accountTextField.text!);
        guard let client = XmppService.instance.getClient(for: account!) else {
            return;
        }
        guard case .connected(_) = client.state else {
            let alert = UIAlertController.init(title: NSLocalizedString("Warning", comment: "alert title"), message: NSLocalizedString("Before changing roster you need to connect to server. Do you wish to do this now?", comment: "alert body"), preferredStyle: .alert);
            alert.addAction(UIAlertAction(title: NSLocalizedString("No", comment: "button label"), style: .cancel, handler: {(alertAction) in
                _ = self.navigationController?.popViewController(animated: true);
            }));
            alert.addAction(UIAlertAction(title: NSLocalizedString("Yes", comment: "button label"), style: .default, handler: {(alertAction) in
                if var account = AccountManager.getAccount(for: self.account!) {
                    account.active = true;
                    try? AccountManager.save(account: account);
                }
            }));
            self.present(alert, animated: true, completion: nil);
            return;
        }
        
        let resultHandler = { (result: Result<Iq, XMPPError>) in
            switch result {
            case .success(_):
                self.updateSubscriptions(client: client)
                DispatchQueue.main.async {
                    self.dismissView();
                }
            case .failure(let error):
                DispatchQueue.main.async {
                    let alert = UIAlertController.init(title: NSLocalizedString("Failure", comment: "alert title"), message: String.localizedStringWithFormat(NSLocalizedString("Server returned an error: %@", comment: "alert body"), error.localizedDescription), preferredStyle: .alert);
                    alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "button label"), style: .default, handler: nil));
                    self.present(alert, animated: true, completion: nil);
                }
            }
        };
        
        if let rosterItem = DBRosterStore.instance.item(for: client, jid: jid!) {
            if rosterItem.name == nameTextField.text {
                updateSubscriptions(client: client);
                self.dismissView();
            } else {
                client.module(.roster).updateItem(jid: jid!, name: nameTextField.text, groups: rosterItem.groups, completionHandler: resultHandler);
            }
        } else {
            client.module(.roster).addItem(jid: jid!, name: nameTextField.text, groups: [], completionHandler: resultHandler);
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return nil;
    }
    
    fileprivate func updateSubscriptions(client: XMPPClient) {
        guard let rosterItem = DBRosterStore.instance.item(for: client, jid: jid!) else {
            return;
        }
        let presenceModule = client.module(.presence);
        DispatchQueue.main.async {
            if self.receivePresenceUpdatesSwitch.isOn && !rosterItem.subscription.isTo {
                presenceModule.subscribe(to: self.jid!, preauth: self.preauth);
            }
            if !self.receivePresenceUpdatesSwitch.isOn && rosterItem.subscription.isTo {
                presenceModule.unsubscribe(from: self.jid!);
            }
            if self.sendPresenceUpdatesSwitch.isOn && !rosterItem.subscription.isFrom {
                presenceModule.subscribed(by: self.jid!);
            }
            if !self.sendPresenceUpdatesSwitch.isOn && rosterItem.subscription.isFrom {
                presenceModule.unsubscribed(by: self.jid!);
            }
        }
    }
    /*
    // MARK: - Navigation

    // In a storyboard-based application, you will often want to do a little preparation before navigation
    override func prepareForSegue(segue: UIStoryboardSegue, sender: AnyObject?) {
        // Get the new view controller using segue.destinationViewController.
        // Pass the selected object to the new view controller.
    }
    */

    func numberOfComponents(in pickerView: UIPickerView) -> Int {
        return 1;
    }
    
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        return AccountManager.getAccounts().count;
    }
    
    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        return AccountManager.getAccounts()[row].stringValue;
    }
    
    func  pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        self.accountTextField.text = self.pickerView(pickerView, titleForRow: row, forComponent: component);
    }
    
}
