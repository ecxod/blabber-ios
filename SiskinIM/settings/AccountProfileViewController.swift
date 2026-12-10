import UIKit
import Martin
import Combine

/// One sheet for the selected account's public profile and local account settings.
final class AccountProfileViewController: UITableViewController {
    private var account: BareJID?
    private let avatar = UIButton(type: .custom)
    private var vcard: VCard?
    private var subscriptions: Set<AnyCancellable> = []
    private var avatarSubscription: AnyCancellable?
    private var loading = UUID()
    private var busy = false

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError("Use init()") }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("My profile", comment: "account tab")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 54
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 136))
        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.layer.cornerRadius = 52; avatar.clipsToBounds = true
        avatar.imageView?.contentMode = .scaleAspectFill
        avatar.accessibilityLabel = NSLocalizedString("Change profile picture", comment: "account profile")
        avatar.accessibilityIdentifier = "account-profile-avatar"
        avatar.addTarget(self, action: #selector(changeAvatar), for: .touchUpInside)
        header.addSubview(avatar)
        NSLayoutConstraint.activate([avatar.centerXAnchor.constraint(equalTo: header.centerXAnchor), avatar.topAnchor.constraint(equalTo: header.topAnchor, constant: 16), avatar.widthAnchor.constraint(equalToConstant: 104), avatar.heightAnchor.constraint(equalToConstant: 104)])
        tableView.tableHeaderView = header
        AccountManager.accountEventsPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reloadAccounts() }.store(in: &subscriptions)
        XmppService.instance.$connectedClients.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.tableView.reloadData() }.store(in: &subscriptions)
        reloadAccounts()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
        loadProfile()
    }
    @objc private func close() { dismiss(animated: true) }
    private func reloadAccounts() {
        let accounts = AccountManager.getAccounts().sorted { $0.stringValue < $1.stringValue }
        let saved = UserDefaults.standard.string(forKey: "blabber.profile.selectedAccount").map { BareJID($0) }
        if account == nil || !accounts.contains(account!) { account = saved.flatMap { accounts.contains($0) ? $0 : nil } ?? accounts.first }
        loadProfile()
    }
    private func loadProfile() {
        loading = UUID(); let token = loading
        avatarSubscription = nil; vcard = nil
        avatar.isEnabled = account != nil
        avatar.setImage(BlabberIconStyle.image(systemName: "person.crop.circle.fill"), for: .normal)
        guard let account = account else { tableView.reloadData(); return }
        UserDefaults.standard.set(account.stringValue, forKey: "blabber.profile.selectedAccount")
        avatarSubscription = AvatarManager.instance.avatarPublisher(for: .init(account: account, jid: account, mucNickname: nil)).avatarPublisher.receive(on: DispatchQueue.main).sink { [weak self] image in
            guard let self = self, self.account == account else { return }
            self.avatar.setImage(image?.withRenderingMode(.alwaysOriginal) ?? BlabberIconStyle.image(systemName: "person.crop.circle.fill"), for: .normal)
        }
        DBVCardStore.instance.vcard(for: account) { [weak self] card in
            DispatchQueue.main.async { guard let self = self, self.loading == token else { return }; self.vcard = card; self.tableView.reloadData() }
        }
        if XmppService.instance.getClient(for: account)?.isConnected == true {
            VCardManager.instance.refreshVCard(for: account, on: account) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self, self.loading == token, case .success(let card) = result else { return }
                    self.vcard = card; self.tableView.reloadData()
                }
            }
        }
        tableView.reloadData()
    }
    override func numberOfSections(in tableView: UITableView) -> Int { account == nil ? 1 : 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard account != nil else { return 1 }
        return section == 0 ? 2 : 3
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? NSLocalizedString("Account", comment: "") : NSLocalizedString("Profile", comment: "account profile section")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0; cell.detailTextLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .subheadline)
        cell.textLabel?.adjustsFontForContentSizeCategory = true; cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.accessoryType = .disclosureIndicator
        guard let account = account else { cell.textLabel?.text = NSLocalizedString("Add account", comment: ""); return cell }
        let config = AccountManager.getAccount(for: account)
        switch (path.section, path.row) {
        case (0, 0): cell.textLabel?.text = NSLocalizedString("Select account", comment: "account profile"); cell.detailTextLabel?.text = account.stringValue; cell.accessibilityIdentifier = "profile-account-selector"
        case (0, 1): cell.textLabel?.text = NSLocalizedString("Account settings", comment: ""); cell.imageView?.image = BlabberIconStyle.image(systemName: "gearshape.fill")
        case (1, 0): cell.textLabel?.text = NSLocalizedString("Change profile picture", comment: "account profile")
        case (1, 1): cell.textLabel?.text = NSLocalizedString("Name, email and other profile details", comment: "account profile"); cell.detailTextLabel?.text = ([vcard?.fn] + (vcard?.emails.map { $0.address } ?? [])).compactMap { $0 }.joined(separator: " · ")
        case (1, 2): cell.textLabel?.text = NSLocalizedString("Display name (PEP)", comment: "account profile"); cell.detailTextLabel?.text = config?.nickname
        default: break
        }
        cell.isUserInteractionEnabled = !busy
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        guard !busy else { return }
        guard let account = account else {
            navigationController?.pushViewController(UIStoryboard(name: "Account", bundle: nil).instantiateViewController(withIdentifier: "AddAccountController"), animated: true); return
        }
        switch (path.section, path.row) {
        case (0, 0):
            let picker = TablePickerViewController<BareJID>(style: .grouped, options: AccountManager.getAccounts().sorted { $0.stringValue < $1.stringValue }, value: account, labelFn: { $0.stringValue })
            picker.sink { [weak self] selected in self?.account = selected; self?.loadProfile() }
            navigationController?.pushViewController(picker, animated: true)
        case (0, 1):
            let settings = UIStoryboard(name: "Account", bundle: nil).instantiateViewController(withIdentifier: "AccountSettingsViewController") as! AccountSettingsViewController
            settings.account = account; navigationController?.pushViewController(settings, animated: true)
        case (1, 0): changeAvatar()
        case (1, 1):
            guard let client = connectedClient() else { return }
            let editor = UIStoryboard(name: "Account", bundle: nil).instantiateViewController(withIdentifier: "VCardEditViewController") as! VCardEditViewController
            editor.client = client; navigationController?.pushViewController(editor, animated: true)
        case (1, 2): editNickname()
        default: break
        }
    }
    @objc private func changeAvatar() {
        guard let account = account else { return }
        navigationController?.pushViewController(PEPProfileViewController(account: account), animated: true)
    }
    private func connectedClient() -> XMPPClient? {
        guard let account = account, let client = XmppService.instance.getClient(for: account), client.isConnected else { show(NSLocalizedString("Connect this account first.", comment: "")); return nil }
        return client
    }
    private func editNickname() {
        guard let account = account, let client = connectedClient() else { return }
        textPrompt(title: NSLocalizedString("Display name (PEP)", comment: "account profile"), value: AccountManager.getAccount(for: account)?.nickname) { text in
            self.busy = true; self.tableView.reloadData()
            let nick = Element(name: "nick", cdata: text, xmlns: "http://jabber.org/protocol/nick")
            client.module(.pubsub).publishItem(at: account, to: "http://jabber.org/protocol/nick", itemId: "current", payload: nick) { result in
                DispatchQueue.main.async {
                    self.busy = false
                    switch result {
                    case .success:
                        if var config = AccountManager.getAccount(for: account) { config.nickname = text; do { try AccountManager.save(account: config, reconnect: false) } catch { self.show(error.localizedDescription) } }
                    case .failure(let error): self.show(error.localizedDescription)
                    }
                    self.tableView.reloadData()
                }
            }
        }
    }
    private func textPrompt(title: String, value: String?, save: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: account?.stringValue, preferredStyle: .alert)
        alert.addTextField { $0.text = value }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Save", comment: ""), style: .default) { [weak alert] _ in
            save(String((alert?.textFields?.first?.text ?? "").prefix(1024)))
        })
        present(alert, animated: true)
    }
    private func show(_ message: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: NSLocalizedString("My profile", comment: "account tab"), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default)); present(alert, animated: true)
    }
}


/// Presence and server diagnostics always belong to one explicit account.
final class AccountStatusViewController: UITableViewController {
    private let account: BareJID
    private var subscriptions: Set<AnyCancellable> = []

    init(account: BareJID) {
        self.account = account
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("Use init(account:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Presence", comment: "account status")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 54
        NotificationCenter.default.publisher(for: AccountPresencePreferences.changed).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.tableView.reloadData() }.store(in: &subscriptions)
        AccountManager.accountEventsPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.tableView.reloadData() }.store(in: &subscriptions)
        XmppService.instance.$connectedClients.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.tableView.reloadData() }.store(in: &subscriptions)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        BlabberHeaderStyle.apply(to: navigationController?.navigationBar)
        tableView.reloadData()
    }
    override func numberOfSections(in tableView: UITableView) -> Int { 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 3 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { account.stringValue }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        NSLocalizedString("Availability, status message and server checks apply only to this account.", comment: "account status scope")
    }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .subheadline)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.accessoryType = .disclosureIndicator
        switch path.row {
        case 0:
            cell.textLabel?.text = NSLocalizedString("Availability", comment: "account profile")
            cell.detailTextLabel?.text = AccountManager.getAccount(for: account)?.active == false ? AccountPresencePreferences.Availability.offline.title : AccountPresencePreferences.value(account: account).availability.title
            cell.accessibilityIdentifier = "account-status-availability"
        case 1:
            cell.textLabel?.text = NSLocalizedString("Status message", comment: "")
            cell.detailTextLabel?.text = AccountPresencePreferences.value(account: account).message ?? XmppService.instance.expectedStatus.value.message
            cell.accessibilityIdentifier = "account-status-message"
        default:
            cell.textLabel?.text = NSLocalizedString("Server features", comment: "account server capabilities")
            cell.detailTextLabel?.text = NSLocalizedString("Check which Blabber features your server supports", comment: "account server capabilities")
            cell.imageView?.image = BlabberIconStyle.image(systemName: "checkmark.shield")
            cell.accessibilityIdentifier = "account-status-server-features"
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        switch path.row {
        case 0: chooseAvailability()
        case 1: editStatusMessage()
        default: navigationController?.pushViewController(ServerAnalysisViewController(account: account), animated: true)
        }
    }
    private func chooseAvailability() {
        let sheet = UIAlertController(title: NSLocalizedString("Availability", comment: "account profile"), message: self.account.stringValue, preferredStyle: .actionSheet)
        for choice in AccountPresencePreferences.Availability.allCases {
            sheet.addAction(UIAlertAction(title: choice.title, style: .default) { _ in
                let previous = AccountPresencePreferences.value(account: self.account)
                var value = previous; value.availability = choice
                if choice == .appDefault { value.message = nil }
                AccountPresencePreferences.set(value, account: self.account)
                do {
                    if var config = AccountManager.getAccount(for: self.account), config.active != (choice != .offline) {
                        config.active = choice != .offline; try AccountManager.save(account: config, reconnect: true)
                    }
                } catch { AccountPresencePreferences.set(previous, account: self.account); self.show(error.localizedDescription) }
                self.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        sheet.popoverPresentationController?.sourceView = tableView
        sheet.popoverPresentationController?.sourceRect = tableView.rectForRow(at: IndexPath(row: 0, section: 0))
        present(sheet, animated: true)
    }
    private func editStatusMessage() {
        textPrompt(title: NSLocalizedString("Status message", comment: ""), value: AccountPresencePreferences.value(account: self.account).message ?? XmppService.instance.expectedStatus.value.message) { text in
            var value = AccountPresencePreferences.value(account: self.account); value.message = text
            AccountPresencePreferences.set(value, account: self.account); self.tableView.reloadData()
        }
    }
    private func textPrompt(title: String, value: String?, save: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: self.account.stringValue, preferredStyle: .alert)
        alert.addTextField { $0.text = value }
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Save", comment: ""), style: .default) { [weak alert] _ in
            save(String((alert?.textFields?.first?.text ?? "").prefix(1024)))
        })
        present(alert, animated: true)
    }
    private func show(_ message: String) {
        let alert = UIAlertController(title: NSLocalizedString("Presence", comment: "account status"), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }
}
