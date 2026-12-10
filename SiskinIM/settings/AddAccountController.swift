//
// AddAccountController.swift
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
import Shared

class AddAccountController: UITableViewController, UITextFieldDelegate {
    
    var account:String?;
    
    @IBOutlet var jidTextField: UITextField!
    
    @IBOutlet var passwordTextField: UITextField!
    
    @IBOutlet var cancelButton: UIBarButtonItem!;
    
    @IBOutlet var saveButton: UIBarButtonItem!
    
    var activityInditcator: UIActivityIndicatorView?;
    
    var xmppClient: XMPPClient?;
    
    var accountValidatorTask: AccountValidatorTask?;
    
    var connectivitySettings = AccountConnectivitySettingsViewController.Settings();
    
//    var onAccountAdded: (() -> Void)?;
    
    override func viewDidLoad() {
        super.viewDidLoad();
        if account != nil {
            jidTextField.text = account;
            passwordTextField.text = AccountManager.getAccountPassword(for: BareJID(account)!);
            jidTextField.isEnabled = false;
            if let acc = AccountManager.getAccount(for: BareJID(account)!) {
                connectivitySettings.disableTLS13 = acc.disableTLS13;
                connectivitySettings.resource = acc.resource;
                if let endpoint = acc.endpoint {
                    connectivitySettings.host = endpoint.host;
                    connectivitySettings.port = endpoint.port;
                    connectivitySettings.useDirectTLS = endpoint.proto == .XMPPS;
                }
            }
        } else {
            navigationController?.navigationItem.leftBarButtonItem = nil;
        }

        saveButton.title = "Save";
        jidTextField.delegate = self;
        passwordTextField.delegate = self;

        jidTextField.placeholder = "user@\(DeploymentPolicy.accountDomain)";
        jidTextField.keyboardType = .emailAddress;
        if #available(iOS 11.0, *) {
            jidTextField.textContentType = .username;
            passwordTextField.textContentType = .password;
        };
    }
    
    override func viewWillAppear(_ animated: Bool) {
        updateSaveButtonState();
        super.viewWillAppear(animated);
    }
    
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated);
    }
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if let advSettingsController = segue.destination as? AccountConnectivitySettingsViewController {
            advSettingsController.values = connectivitySettings;
        }
    }
    
    override func viewWillDisappear(_ animated: Bool) {
//        onAccountAdded = nil;
        super.viewWillDisappear(animated);
    }
    
    @IBAction func jidTextFieldChanged(_ sender: UITextField) {
        updateSaveButtonState();
    }
    
    @IBAction func passwordTextFieldChanged(_ sender: AnyObject) {
        updateSaveButtonState();
    }

    func updateSaveButtonState() {
        let jid = BareJID(jidTextField.text);
        let allowed = jid.map { DeploymentPolicy.allowsAccount(localPart: $0.localPart, domain: $0.domain) } ?? false;
        saveButton.isEnabled = allowed && connectivitySettings.valid && !(passwordTextField.text?.isEmpty ?? true);
    }
    
    @IBAction func saveClicked(_ sender: UIBarButtonItem) {
        //saveAccount();
        validateAccount();
    }
    
    func validateAccount() {
        guard let jid = BareJID(self.jidTextField.text),
              DeploymentPolicy.allowsAccount(localPart: jid.localPart, domain: jid.domain),
              let password = self.passwordTextField.text, !password.isEmpty else {
            return;
        }
        
        guard connectivitySettings.valid else { return }
        let endpoint: SocketConnectorNetwork.Endpoint?
        if let host = connectivitySettings.host, let port = connectivitySettings.port {
            endpoint = .init(proto: connectivitySettings.useDirectTLS ? .XMPPS : .XMPP, host: host, port: port)
        } else { endpoint = nil }
        let review = ServerAnalysisViewController(account: jid, password: password, endpoint: endpoint, resource: connectivitySettings.resource, disableTLS13: connectivitySettings.disableTLS13) { [weak self] in
            guard let self = self else { throw DeploymentPolicy.Violation.account }
            var config = AccountManager.getAccount(for: jid) ?? AccountManager.Account(name: jid)
            config.password = password; config.endpoint = endpoint; config.resource = self.connectivitySettings.resource
            config.disableTLS13 = self.connectivitySettings.disableTLS13
            config.acceptCertificate(nil)
            try AccountManager.save(account: config)
            self.dismissView()
        }
        navigationController?.pushViewController(review, animated: true)
    }

    func saveAccount(acceptedCertificate: SslCertificateInfo?) {
        guard let jid = BareJID(jidTextField.text) else {
            return;
        }
        var account = AccountManager.getAccount(for: jid) ?? AccountManager.Account(name: jid);
        account.acceptCertificate(acceptedCertificate);
        account.password = passwordTextField.text!;
        if let host = connectivitySettings.host, let port = connectivitySettings.port {
            account.endpoint = .init(proto: connectivitySettings.useDirectTLS ? .XMPPS : .XMPP, host: host, port: port)
        }
        account.disableTLS13 = connectivitySettings.disableTLS13;

        var cancellables: Set<AnyCancellable> = [];
        do {
            try AccountManager.save(account: account);
            self.dismissView();
            (UIApplication.shared.delegate as? AppDelegate)?.showSetup(value: false);
        } catch {
            self.hideIndicator();
            cancellables.removeAll();
            let alert = UIAlertController(title: NSLocalizedString("Error", comment: "alert title"), message: String.localizedStringWithFormat(NSLocalizedString("It was not possible to save account details: %@", comment: "alert body"), error.localizedDescription), preferredStyle: .alert);
            alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: "button label"), style: .default));
            self.present(alert, animated: true, completion: nil);
        }
    }
    
    @IBAction func cancelClicked(_ sender: UIBarButtonItem) {
        dismissView();
    }
    
    func dismissView() {
        let dismiss = self.view.window?.rootViewController is SetupViewController;
//        onAccountAdded = nil;
        accountValidatorTask?.finish();
        accountValidatorTask = nil;
        
        if dismiss { navigationController?.dismiss(animated: true) }
        else if let navigation = navigationController, let index = navigation.viewControllers.firstIndex(where: { $0 === self }), index > 0 {
            navigation.popToViewController(navigation.viewControllers[index - 1], animated: true)
        } else { navigationController?.dismiss(animated: true) }

    }
    
    override func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        if indexPath.section == 0 && indexPath.row == 0 && !jidTextField.isEnabled {
            return nil;
        }
        return indexPath;
    }
    
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField == jidTextField {
            passwordTextField.becomeFirstResponder();
        } else {
            DispatchQueue.main.async {
                self.validateAccount();
            }
        }
        textField.resignFirstResponder();
        return false;
    }
    
    func handleResult(result: Result<Void,ErrorCondition>) {
        let acceptedCertificate = accountValidatorTask?.acceptedCertificate;
        self.accountValidatorTask = nil;
        switch result {
        case .failure(let errorCondition):
            self.hideIndicator();
            self.saveButton.isEnabled = true;
            var error = "";
            switch errorCondition {
            case .not_authorized:
                error = NSLocalizedString("Login and password do not match.", comment: "error message");
            default:
                error = NSLocalizedString("It was not possible to contact XMPP server and sign in.", comment: "error message");
            }
            let alert = UIAlertController(title: NSLocalizedString("Error", comment: "alert title"), message:  error, preferredStyle: .alert);
            alert.addAction(UIAlertAction(title: NSLocalizedString("Close", comment: "button label"), style: .cancel, handler: nil));
            self.present(alert, animated: true, completion: nil);
        case .success(_):
            self.saveAccount(acceptedCertificate: acceptedCertificate);
        }
    }
    
    func showIndicator() {
        if activityInditcator != nil {
            hideIndicator();
        }
        activityInditcator = UIActivityIndicatorView(style: .medium);
        activityInditcator?.center = CGPoint(x: view.frame.width/2, y: view.frame.height/2);
        activityInditcator!.isHidden = false;
        activityInditcator!.startAnimating();
        view.addSubview(activityInditcator!);
        view.bringSubviewToFront(activityInditcator!);
    }
    
    func hideIndicator() {
        activityInditcator?.stopAnimating();
        activityInditcator?.removeFromSuperview();
        activityInditcator = nil;
    }
    
    class AccountValidatorTask: EventHandler {
        
        private var cancellables: Set<AnyCancellable> = [];
        var client: XMPPClient? {
            willSet {
                if newValue != nil {
                    newValue?.eventBus.register(handler: self, for: SaslModule.SaslAuthSuccessEvent.TYPE, SaslModule.SaslAuthFailedEvent.TYPE);
                }
            }
            didSet {
                cancellables.removeAll();
                if oldValue != nil {
                    _ = oldValue?.disconnect(true);
                    oldValue?.eventBus.unregister(handler: self, for: SaslModule.SaslAuthSuccessEvent.TYPE, SaslModule.SaslAuthFailedEvent.TYPE);
                }
                client?.$state.sink(receiveValue: { [weak self] state in self?.changedState(state) }).store(in: &cancellables);
            }
        }
        
        var callback: ((Result<Void,ErrorCondition>)->Void)? = nil;
        weak var controller: UIViewController?;
        var dispatchQueue = DispatchQueue(label: "accountValidatorSync");
        
        var acceptedCertificate: SslCertificateInfo? = nil;
        
        init(controller: UIViewController) {
            self.controller = controller;
            initClient();
        }
        
        fileprivate func initClient() {
            self.client = XMPPClient();
            _ = client?.modulesManager.register(StreamFeaturesModule());
            _ = client?.modulesManager.register(SaslModule());
            _ = client?.modulesManager.register(TLSRequiredAuthModule());
        }
        
        public func check(account: BareJID, password: String, connectivitySettings: AccountConnectivitySettingsViewController.Settings, callback: @escaping (Result<Void,ErrorCondition>)->Void) {
            guard DeploymentPolicy.allowsAccount(localPart: account.localPart, domain: account.domain) else {
                callback(.failure(.not_allowed));
                return;
            }
            self.callback = callback;
            client?.connectionConfiguration.useSeeOtherHost = false;
            client?.connectionConfiguration.userJid = account;
            client?.connectionConfiguration.modifyConnectorOptions(type: SocketConnectorNetwork.Options.self, { options in
                if let host = connectivitySettings.host, let port = connectivitySettings.port {
                    options.connectionDetails = .init(proto: connectivitySettings.useDirectTLS ? .XMPPS : .XMPP, host: host, port: port)
                } else { options.connectionDetails = nil }
                options.dnsResolver = XMPPDNSSrvResolver(directTlsEnabled: true)
                options.networkProcessorProviders.append(connectivitySettings.disableTLS13 ? SSLProcessorProvider(supportedTlsVersions: TLSVersion.TLSv1_2...TLSVersion.TLSv1_2) : SSLProcessorProvider());
            })
            client?.connectionConfiguration.credentials = .password(password: password, authenticationName: nil, cache: nil);
            client?.login();
        }
        
        public func handle(event: Event) {
            dispatchQueue.sync {
                guard let callback = self.callback else {
                    return;
                }
                var param: ErrorCondition? = nil;
                switch event {
                case is SaslModule.SaslAuthSuccessEvent:
                    param = nil;
                case is SaslModule.SaslAuthFailedEvent:
                    param = ErrorCondition.not_authorized;
                default:
                    param = ErrorCondition.service_unavailable;
                }
                
                DispatchQueue.main.async {
                    if let error = param {
                        callback(.failure(error));
                    } else {
                        callback(.success(Void()));
                    }
                }
                self.finish();
            }
        }
        
        func changedState(_ state: XMPPClient.State) {
            dispatchQueue.sync {
                guard let callback = self.callback else {
                    return;
                }
                
                switch state {
                case .disconnected(let reason):
                    switch reason {
                    case .sslCertError(let trust):
                        self.callback = nil;
                        let certData = SslCertificateInfo(trust: trust);
                        let alert = CertificateErrorAlert.create(domain: self.client!.sessionObject.userBareJid!.domain, certData: certData, onAccept: {
                            self.acceptedCertificate = certData;
                            self.client?.connectionConfiguration.modifyConnectorOptions(type: SocketConnectorNetwork.Options.self, { options in
                                options.networkProcessorProviders.append(SSLProcessorProvider());
                                options.sslCertificateValidation = .fingerprint(certData.details.fingerprintSha1);
                            });
                            self.callback = callback;
                            self.client?.login();
                        }, onDeny: {
                            self.finish();
                            callback(.failure(ErrorCondition.service_unavailable));
                        })
                        DispatchQueue.main.async {
                            self.controller?.present(alert, animated: true, completion: nil);
                        }
                        return;
                    default:
                        break;
                    }
                    DispatchQueue.main.async {
                        callback(.failure(.service_unavailable));
                    }
                    self.finish();
                default:
                    break;
                }
            }
        }
        
        public func finish() {
            self.callback = nil;
            self.client = nil;
            self.controller = nil;
        }
    }
}

/// The same server choice is used for new registrations and existing accounts.
final class AccountServerChoiceViewController: UITableViewController {
    private let register: Bool
    init(register: Bool) { self.register = register; super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Use init(register:)") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Choose server", comment: "account onboarding")
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
    }
    @objc private func cancel() {
        if navigationController?.viewControllers.first === self { dismiss(animated: true) }
        else { navigationController?.popViewController(animated: true) }
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 2 }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.text = path.row == 0 ? "XMPP.de" : NSLocalizedString("Other server", comment: "account onboarding")
        cell.detailTextLabel?.text = NSLocalizedString(path.row == 0 ? "Username and password" : "DNS/SRV discovery with editable connection settings", comment: "account onboarding")
        cell.textLabel?.numberOfLines = 0; cell.detailTextLabel?.numberOfLines = 0
        cell.accessoryType = .disclosureIndicator
        cell.accessibilityIdentifier = path.row == 0 ? "onboarding-xmpp-de" : "onboarding-other-server"
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        navigationController?.pushViewController(AccountConnectionSetupViewController(register: register, foreign: path.row == 1), animated: true)
    }
}

final class AccountConnectionSetupViewController: UITableViewController {
    private let register: Bool
    private let foreign: Bool
    private let username = UITextField()
    private let password = UITextField()
    private let domain = UITextField()
    private let host = UITextField()
    private let port = UITextField()
    private let resource = UITextField()
    private let automatic = UISwitch()
    private let tls = UISegmentedControl(items: ["STARTTLS", "TLS"])
    private let resolver = XMPPDNSSrvResolver(directTlsEnabled: true)
    private var dnsGeneration = UUID()
    private var lastDomain = ""
    private var dnsStatus = ""
    init(register: Bool, foreign: Bool) { self.register = register; self.foreign = foreign; super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Use init(register:foreign:)") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = foreign ? NSLocalizedString("Other server", comment: "account onboarding") : "XMPP.de"
        tableView.keyboardDismissMode = .onDrag
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 58
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: NSLocalizedString(register ? "Create account" : "Connect and check", comment: "account onboarding"), style: .done, target: self, action: #selector(proceed))
        let fields = [(username, "Username", "username"), (password, "Password", "password"), (domain, "Server domain", "domain"), (host, "Connection host", "host"), (port, "Port", "port"), (resource, "Resource (optional)", "resource")]
        for (field, label, identifier) in fields {
            field.placeholder = NSLocalizedString(label, comment: "account onboarding field")
            field.accessibilityLabel = field.placeholder
            field.accessibilityIdentifier = "onboarding-" + identifier
            field.autocapitalizationType = .none; field.autocorrectionType = .no
            field.font = .preferredFont(forTextStyle: .body)
            field.adjustsFontForContentSizeCategory = true
            field.addTarget(self, action: #selector(changed(_:)), for: .editingChanged)
        }
        password.isSecureTextEntry = true
        password.textContentType = register ? .newPassword : .password
        username.textContentType = .username
        domain.keyboardType = .URL; host.keyboardType = .URL; port.keyboardType = .numberPad
        domain.text = foreign ? "" : DeploymentPolicy.accountDomain
        port.text = "5222"; tls.selectedSegmentIndex = 0
        automatic.isOn = true
        automatic.accessibilityIdentifier = "onboarding-dns-auto"
        automatic.addTarget(self, action: #selector(automaticChanged), for: .valueChanged)
        tls.accessibilityIdentifier = "onboarding-tls-mode"
        tls.addTarget(self, action: #selector(tlsChanged), for: .valueChanged)
        domain.addTarget(self, action: #selector(resolveDomain), for: .editingDidEnd)
        updateButton()
    }
    override func numberOfSections(in tableView: UITableView) -> Int { foreign ? 2 : 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? (foreign ? 3 : 2) : 6 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        NSLocalizedString(section == 0 ? "Account" : "Connection", comment: "account onboarding")
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 { return NSLocalizedString(register ? "The server may request additional registration fields or a CAPTCHA. Compatibility is checked after registration." : "Server support is checked before the account is saved.", comment: "account onboarding") }
        return [NSLocalizedString("DNS/SRV settings are suggested automatically. Editing host, port or TLS switches to manual settings. TLS always verifies the account domain.", comment: "account onboarding"), dnsStatus].filter { !$0.isEmpty }.joined(separator: "\n")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        var field: UITextField?
        if path.section == 0 { field = [username, password, domain][path.row] }
        else {
            switch path.row {
            case 0: cell.textLabel?.text = NSLocalizedString("Automatic DNS/SRV", comment: "account onboarding"); cell.accessoryView = automatic
            case 1: field = host
            case 2: field = port
            case 3: cell.textLabel?.text = NSLocalizedString("TLS mode", comment: "account onboarding"); cell.accessoryView = tls
            case 4: field = resource
            default:
                cell.textLabel?.text = NSLocalizedString("Discover settings again", comment: "account onboarding")
                cell.textLabel?.textColor = view.tintColor; cell.selectionStyle = .default
                cell.accessibilityIdentifier = "onboarding-dns-refresh"
            }
        }
        if let field = field {
            cell.contentView.addSubview(field)
            field.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([field.leadingAnchor.constraint(equalTo: cell.contentView.layoutMarginsGuide.leadingAnchor), field.trailingAnchor.constraint(equalTo: cell.contentView.layoutMarginsGuide.trailingAnchor), field.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 14), field.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -14), field.heightAnchor.constraint(greaterThanOrEqualToConstant: 24)])
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        if path.section == 1 && path.row == 5 { automatic.isOn = true; resolveDomain() }
    }
    @objc private func changed(_ field: UITextField) {
        if field === host || field === port { automatic.isOn = false; dnsGeneration = UUID() }
        if field === domain { dnsGeneration = UUID(); lastDomain = "" }
        updateButton()
    }
    @objc private func tlsChanged() { automatic.isOn = false; dnsGeneration = UUID(); updateButton() }
    @objc private func automaticChanged() { dnsGeneration = UUID(); if automatic.isOn { resolveDomain() }; updateButton() }
    private var jid: BareJID? {
        let name = (username.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let server = (domain.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let result = BareJID(name.contains("@") ? name : name + "@" + server)
        guard result.domain.lowercased() == server, DeploymentPolicy.allowsAccount(localPart: result.localPart, domain: result.domain) else { return nil }
        return result
    }
    private var validConnection: Bool {
        if !foreign || automatic.isOn { return true }
        return DeploymentPolicy.allowsServiceHost(host.text ?? "") && Int(port.text ?? "").map { (1...65535).contains($0) } == true
    }
    private func updateButton() {
        navigationItem.rightBarButtonItem?.isEnabled = jid != nil && !(password.text?.isEmpty ?? true) && validConnection && (resource.text?.utf8.count ?? 0) <= 1023
    }
    @objc private func resolveDomain() {
        guard foreign, automatic.isOn else { return }
        let server = (domain.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard DeploymentPolicy.allowsServiceHost(server) else { return }
        let token = UUID(); dnsGeneration = token; lastDomain = server
        dnsStatus = NSLocalizedString("Looking up DNS/SRV…", comment: "account onboarding")
        host.text = server; port.text = "5222"; tls.selectedSegmentIndex = 0
        tableView.reloadData()
        resolver.resolve(domain: server, for: BareJID(server)) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, self.dnsGeneration == token, self.automatic.isOn, self.lastDomain == server else { return }
                // Martin exposes SRV records through Codable, but keeps their fields internal.
                struct Suggestion: Decodable { let target: String; let port: Int; let directTls: Bool }
                if case .success(let records) = result, let record = records.record(), let data = try? JSONEncoder().encode(record),
                   let suggestion = try? JSONDecoder().decode(Suggestion.self, from: data), DeploymentPolicy.allowsServiceHost(suggestion.target), (1...65535).contains(suggestion.port) {
                    self.host.text = suggestion.target; self.port.text = String(suggestion.port); self.tls.selectedSegmentIndex = suggestion.directTls ? 1 : 0
                    self.dnsStatus = NSLocalizedString("DNS/SRV settings found. Automatic mode keeps server failover enabled.", comment: "account onboarding")
                } else { self.dnsStatus = NSLocalizedString("No usable SRV record found. Automatic connection uses the domain and STARTTLS on port 5222.", comment: "account onboarding") }
                self.tableView.reloadData(); self.updateButton()
            }
        }
    }
    @objc private func proceed() {
        view.endEditing(true)
        guard let account = jid, let secret = password.text, !secret.isEmpty, validConnection else { return }
        let endpoint: SocketConnectorNetwork.Endpoint?
        if !foreign { endpoint = .init(proto: .XMPPS, host: DeploymentPolicy.xmppHost, port: DeploymentPolicy.xmppPort) }
        else if automatic.isOn { endpoint = nil }
        else { endpoint = .init(proto: tls.selectedSegmentIndex == 1 ? .XMPPS : .XMPP, host: host.text!, port: Int(port.text!)!) }
        let chosenResource = (resource.text?.isEmpty ?? true) ? nil : resource.text
        if register {
            let controller = RegisterAccountController.instantiate(fromAppStoryboard: .Account)
            controller.account = account; controller.password = secret
            controller.onboardingCompleted = { [weak self] in self?.finish() }
            controller.connectivitySettings.host = endpoint?.host; controller.connectivitySettings.port = endpoint?.port
            controller.connectivitySettings.useDirectTLS = endpoint?.proto == .XMPPS
            controller.connectivitySettings.resource = chosenResource
            navigationController?.pushViewController(controller, animated: true)
        } else { review(account: account, password: secret, endpoint: endpoint, resource: chosenResource) }
    }
    private func review(account: BareJID, password: String, endpoint: SocketConnectorNetwork.Endpoint?, resource: String?) {
        let review = ServerAnalysisViewController(account: account, password: password, endpoint: endpoint, resource: resource) { [weak self] in
            guard let self = self else { throw DeploymentPolicy.Violation.account }
            var config = AccountManager.getAccount(for: account) ?? AccountManager.Account(name: account)
            config.password = password; config.endpoint = endpoint; config.resource = resource
            config.acceptCertificate(nil)
            try AccountManager.save(account: config)
            self.finish()
        }
        navigationController?.pushViewController(review, animated: true)
    }
    private func finish() {
        password.text = nil
        if navigationController?.presentingViewController != nil { navigationController?.dismiss(animated: true) }
        else { navigationController?.popToViewController(navigationController!.viewControllers.first!, animated: true) }
        (UIApplication.shared.delegate as? AppDelegate)?.showSetup(value: false)
    }
}
