//
// AccountConnectivitySettingsViewController.swift
//
// Siskin IM
// Copyright (C) 2022 "Tigase, Inc." <office@tigase.com>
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

import Foundation
import UIKit
import Shared

class AccountConnectivitySettingsViewController: UITableViewController {
    
    @IBOutlet var disableTls13Cell: UITableViewCell?;
    @IBOutlet var useDirectTlsCell: UITableViewCell?;
    
    @IBOutlet var hostField: UITextField?;
    @IBOutlet var portField: UITextField?;
    private var disableTls13Switch = UISwitch();
    private var useDirectTlsSwitch = UISwitch();

    var values: Settings?;
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.disableTls13Cell!.accessoryView = disableTls13Switch
        self.useDirectTlsCell!.accessoryView = useDirectTlsSwitch
        useDirectTlsSwitch.addTarget(self, action: #selector(tlsChanged), for: .valueChanged)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hostField?.text = values?.host
        hostField?.isEnabled = true
        portField?.text = values?.port.map(String.init)
        portField?.isEnabled = true
        hostField?.placeholder = NSLocalizedString("Automatic DNS/SRV", comment: "account onboarding")
        portField?.placeholder = NSLocalizedString("Automatic", comment: "account onboarding")
        useDirectTlsSwitch.isOn = values?.useDirectTLS ?? false
        disableTls13Switch.isOn = values?.disableTLS13 ?? false
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveValues()
    }
    private func saveValues() {
        let host = hostField?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        values?.host = host.isEmpty ? nil : host
        let text = portField?.text ?? ""
        values?.port = text.isEmpty && host.isEmpty ? nil : Int(text)
        values?.useDirectTLS = useDirectTlsSwitch.isOn
        values?.disableTLS13 = disableTls13Switch.isOn
    }
    @objc private func tlsChanged() {
        if !(hostField?.text?.isEmpty ?? true), portField?.text == "5222" || portField?.text == "5223" { portField?.text = useDirectTlsSwitch.isOn ? "5223" : "5222" }
        saveValues()
    }
    @IBAction func textFieldDidChange(_ sender: Any) { saveValues() }
    func updateUseDirectTLS() { saveValues() }

    class Settings {
        var host: String?;
        var port: Int?;
        var useDirectTLS: Bool = false;
        var resource: String?
        var valid: Bool {
            if host == nil && port == nil { return true }
            return host.map(DeploymentPolicy.allowsServiceHost) == true && port.map { (1...65535).contains($0) } == true
        }
        var disableTLS13: Bool = false;
    }
    
}
